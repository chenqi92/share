using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Linq;
using CommunityToolkit.Mvvm.ComponentModel;
using MeshDrop.Mock;
using MeshDrop.Models;
using MeshDrop.Transport;
using Microsoft.UI.Xaml;

namespace MeshDrop.ViewModels;

public enum ShellSection { Discovery, Chat, Transfers, History, Clipboard, Trust, Settings }
public enum SidebarListMode { Nearby, Conversations }

public sealed partial class SidebarPeerItem : ObservableObject
{
    public string Key { get; set; } = "";
    public string Id { get; set; } = "";
    public string Fingerprint { get; set; } = "";
    public string Initials { get; set; } = "·";
    public string ColorHex { get; set; } = "#9AD0FF";
    public MockKind Kind { get; set; } = MockKind.Mac;

    [ObservableProperty] private string _name = "";
    [ObservableProperty] private string _subtitle = "";
    [ObservableProperty] private string _timeText = "";
    [ObservableProperty] private bool _isOnline;
    [ObservableProperty] private bool _isTrusted;
    [ObservableProperty] private bool _viaVpn;
    [ObservableProperty] private bool _isSelected;

    public Visibility OnlineDotVisibility => IsOnline ? Visibility.Visible : Visibility.Collapsed;
    public Visibility OfflineDotVisibility => IsOnline ? Visibility.Collapsed : Visibility.Visible;
    public Visibility TrustedVisibility => IsTrusted ? Visibility.Visible : Visibility.Collapsed;
    public Visibility VpnVisibility => ViaVpn ? Visibility.Visible : Visibility.Collapsed;
    public Visibility TimeVisibility => string.IsNullOrEmpty(TimeText) ? Visibility.Collapsed : Visibility.Visible;
    public Visibility SelectedBarVisibility => IsSelected ? Visibility.Visible : Visibility.Collapsed;

    partial void OnIsOnlineChanged(bool value)
    {
        OnPropertyChanged(nameof(OnlineDotVisibility));
        OnPropertyChanged(nameof(OfflineDotVisibility));
    }

    partial void OnIsTrustedChanged(bool value) => OnPropertyChanged(nameof(TrustedVisibility));
    partial void OnViaVpnChanged(bool value) => OnPropertyChanged(nameof(VpnVisibility));
    partial void OnTimeTextChanged(string value) => OnPropertyChanged(nameof(TimeVisibility));
    partial void OnIsSelectedChanged(bool value) => OnPropertyChanged(nameof(SelectedBarVisibility));

    public void UpdateFrom(SidebarPeerItem other)
    {
        Id = other.Id;
        Fingerprint = other.Fingerprint;
        Name = other.Name;
        Subtitle = other.Subtitle;
        TimeText = other.TimeText;
        IsOnline = other.IsOnline;
        IsTrusted = other.IsTrusted;
        ViaVpn = other.ViaVpn;
        IsSelected = other.IsSelected;
    }
}

public sealed partial class ShellViewModel : ObservableObject
{
    private readonly ShareEngine _engine = ShareEngine.Shared;

    [ObservableProperty]
    private ShellSection _section = ShellSection.Discovery;

    [ObservableProperty]
    private SidebarListMode _listMode = SidebarListMode.Nearby;

    [ObservableProperty]
    private string _selectedPeerId = "";

    [ObservableProperty]
    private string _selectedPeerKey = "";

    [ObservableProperty]
    private string _searchQuery = "";

    public ObservableCollection<MockDevice> Devices { get; }
    public ObservableCollection<SidebarPeerItem> FilteredPeers { get; } = new();

    public string SelfDisplayName => _engine.DisplayName;
    public string SelfIp => string.IsNullOrEmpty(_engine.LocalIp) ? "—" : _engine.LocalIp;

    public string StatusText
    {
        get
        {
            if (_engine.IsStarting) return $"● {I18n.T("status.scanning")}";
            if (_engine.LastError is { } err) return $"● ERROR · {err}";
            if (!_engine.IsRunning) return $"● {I18n.T("status.offline")}";
            return $"● {I18n.T("status.online")} · {_engine.LocalIp} · {I18n.T("status.peersFormat", Devices.Count)}";
        }
    }

    public string NearbyCount => _engine.Devices.Count.ToString();
    public Visibility NearbyBadgeVisibility => _engine.Devices.Count > 0 ? Visibility.Visible : Visibility.Collapsed;

    private int _cachedConversationCount;
    public int ConversationCountValue => _cachedConversationCount;
    public string ConversationCount => _cachedConversationCount.ToString();
    public Visibility ConversationBadgeVisibility => _cachedConversationCount > 0 ? Visibility.Visible : Visibility.Collapsed;

    public string SelfInitials => EngineProjection.Initials(_engine.DisplayName);
    public string SelfColor => EngineProjection.ColorFromId(_engine.Identity.Id);

    private int ActiveTransfersCount => _engine.PendingFileOffers.Count + _engine.History.Count(h =>
        h.Status is TransferStatus.Transferring
            or TransferStatus.Pending
            or TransferStatus.WaitingApproval);

    public string ActiveTransfersText => ActiveTransfersCount.ToString();
    public Visibility ActiveTransfersVisibility => ActiveTransfersCount > 0 ? Visibility.Visible : Visibility.Collapsed;

    public int PendingPairingsCount => _engine.PendingPairings.Count;
    public string PendingPairingsText => PendingPairingsCount.ToString();
    public Visibility PendingPairingsVisibility => PendingPairingsCount > 0 ? Visibility.Visible : Visibility.Collapsed;

    public int ClipboardInboxCount => _engine.ClipboardInbox.Count;
    public string ClipboardBadgeText => ClipboardInboxCount.ToString();
    public Visibility ClipboardBadgeVisibility => ClipboardInboxCount > 0 ? Visibility.Visible : Visibility.Collapsed;

    public Visibility EmptyListVisibility => FilteredPeers.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    public string EmptyListText => ListMode == SidebarListMode.Nearby
        ? I18n.T("newSession.emptyTitle")
        : "暂无会话记录";

    public static string KeyFor(Device d) =>
        !string.IsNullOrEmpty(d.Fingerprint) ? d.Fingerprint : d.Id;

    public static string KeyFor(string id, string? fingerprint) =>
        !string.IsNullOrEmpty(fingerprint) ? fingerprint : id;

    public ShellViewModel()
    {
        Devices = new ProjectedCollection<Device, MockDevice>(_engine.Devices, d => d.ToMock());
        _engine.Devices.CollectionChanged += (_, _) => RefreshAll();
        _engine.History.CollectionChanged += (_, e) =>
        {
            // 传输进度高频 Replace 不改变会话列表顺序与摘要，直接跳过避免每秒重建侧栏
            if (e.Action == System.Collections.Specialized.NotifyCollectionChangedAction.Replace)
            {
                NotifyBadges();
                return;
            }
            RefreshAll();
        };
        _engine.Trusted.CollectionChanged += (_, _) => RefreshAll();
        _engine.PendingFileOffers.CollectionChanged += (_, _) => NotifyBadges();
        _engine.PendingPairings.CollectionChanged += (_, _) => NotifyBadges();
        _engine.ClipboardInbox.CollectionChanged += (_, _) => NotifyBadges();
        _engine.PropertyChanged += (_, e) =>
        {
            switch (e.PropertyName)
            {
                case nameof(ShareEngine.IsStarting):
                case nameof(ShareEngine.IsRunning):
                case nameof(ShareEngine.LastError):
                case nameof(ShareEngine.LocalIp):
                    OnPropertyChanged(nameof(StatusText));
                    OnPropertyChanged(nameof(SelfIp));
                    break;
                case nameof(ShareEngine.DisplayName):
                    OnPropertyChanged(nameof(SelfDisplayName));
                    OnPropertyChanged(nameof(SelfInitials));
                    OnPropertyChanged(nameof(SelfColor));
                    break;
            }
        };
        UpdateConversationCount();
        RebuildPeerList();
    }

    partial void OnListModeChanged(SidebarListMode value) => RebuildPeerList();
    partial void OnSearchQueryChanged(string value) => RebuildPeerList();

    // 切换选中设备或切换 Section 时仅原地翻转 IsSelected，绝不 Clear 重建整个侧栏列表！
    partial void OnSelectedPeerKeyChanged(string value) => UpdateSelectionInPlace();
    partial void OnSectionChanged(ShellSection value) => UpdateSelectionInPlace();

    public void SetSelectedPeer(string peerId, string? fingerprint = null)
    {
        SelectedPeerId = peerId;
        var online = _engine.Devices.FirstOrDefault(d =>
            string.Equals(d.Id, peerId, StringComparison.OrdinalIgnoreCase)
            || (!string.IsNullOrEmpty(fingerprint) && string.Equals(d.Fingerprint, fingerprint, StringComparison.OrdinalIgnoreCase)));
        SelectedPeerKey = online is not null ? KeyFor(online) : KeyFor(peerId, fingerprint);
    }

    private void UpdateSelectionInPlace()
    {
        var showSelection = Section == ShellSection.Chat;
        for (var i = 0; i < FilteredPeers.Count; i++)
        {
            var item = FilteredPeers[i];
            item.IsSelected = showSelection && string.Equals(item.Key, SelectedPeerKey, StringComparison.OrdinalIgnoreCase);
        }
    }

    private void UpdateConversationCount()
    {
        var keys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var d in _engine.Devices) keys.Add(KeyFor(d));
        foreach (var h in _engine.History) keys.Add(KeyFor(h.Peer));
        if (_cachedConversationCount != keys.Count)
        {
            _cachedConversationCount = keys.Count;
            OnPropertyChanged(nameof(ConversationCount));
            OnPropertyChanged(nameof(ConversationBadgeVisibility));
        }
    }

    private void RefreshAll()
    {
        UpdateConversationCount();
        OnPropertyChanged(nameof(StatusText));
        OnPropertyChanged(nameof(NearbyCount));
        OnPropertyChanged(nameof(NearbyBadgeVisibility));
        NotifyBadges();
        RebuildPeerList();
    }

    private void NotifyBadges()
    {
        OnPropertyChanged(nameof(ActiveTransfersText));
        OnPropertyChanged(nameof(ActiveTransfersVisibility));
        OnPropertyChanged(nameof(PendingPairingsText));
        OnPropertyChanged(nameof(PendingPairingsVisibility));
        OnPropertyChanged(nameof(ClipboardBadgeText));
        OnPropertyChanged(nameof(ClipboardBadgeVisibility));
    }

    private void RebuildPeerList()
    {
        var source = ListMode == SidebarListMode.Nearby
            ? BuildNearbyPeers()
            : BuildConversationPeers();

        var q = (SearchQuery ?? "").Trim();
        if (q.Length > 0)
        {
            source = source.Where(p =>
                p.Name.Contains(q, StringComparison.OrdinalIgnoreCase)
                || p.Subtitle.Contains(q, StringComparison.OrdinalIgnoreCase)).ToList();
        }

        SyncPeerCollectionInPlace(source);

        OnPropertyChanged(nameof(EmptyListVisibility));
        OnPropertyChanged(nameof(EmptyListText));
    }

    private void SyncPeerCollectionInPlace(List<SidebarPeerItem> desired)
    {
        if (desired.Count == 0)
        {
            if (FilteredPeers.Count > 0) FilteredPeers.Clear();
            return;
        }

        var existingByKey = new Dictionary<string, SidebarPeerItem>(StringComparer.OrdinalIgnoreCase);
        for (var i = 0; i < FilteredPeers.Count; i++)
            existingByKey[FilteredPeers[i].Key] = FilteredPeers[i];

        var desiredKeys = new HashSet<string>(desired.Select(d => d.Key), StringComparer.OrdinalIgnoreCase);
        for (var i = FilteredPeers.Count - 1; i >= 0; i--)
        {
            if (!desiredKeys.Contains(FilteredPeers[i].Key))
                FilteredPeers.RemoveAt(i);
        }

        for (var targetIdx = 0; targetIdx < desired.Count; targetIdx++)
        {
            var next = desired[targetIdx];
            if (existingByKey.TryGetValue(next.Key, out var existing))
            {
                existing.UpdateFrom(next);
                var currentIdx = FilteredPeers.IndexOf(existing);
                if (currentIdx >= 0 && currentIdx != targetIdx)
                    FilteredPeers.Move(currentIdx, targetIdx);
            }
            else
            {
                FilteredPeers.Insert(targetIdx, next);
            }
        }
    }

    private List<SidebarPeerItem> BuildNearbyPeers()
    {
        var trustedFps = new HashSet<string>(_engine.Trusted.Select(t => t.Fingerprint), StringComparer.OrdinalIgnoreCase);
        var list = new List<SidebarPeerItem>(_engine.Devices.Count);
        foreach (var d in _engine.Devices)
        {
            var key = KeyFor(d);
            list.Add(new SidebarPeerItem
            {
                Key = key,
                Id = d.Id,
                Fingerprint = d.Fingerprint,
                Name = d.Name,
                Initials = EngineProjection.Initials(d.Name),
                ColorHex = EngineProjection.ColorFromId(d.Id),
                Kind = ToKind(d.Os),
                Subtitle = d.Host ?? d.Os.ToRaw(),
                TimeText = "",
                IsOnline = true,
                IsTrusted = !string.IsNullOrEmpty(d.Fingerprint) && trustedFps.Contains(d.Fingerprint),
                ViaVpn = d.ViaVpn,
                IsSelected = Section == ShellSection.Chat && string.Equals(key, SelectedPeerKey, StringComparison.OrdinalIgnoreCase),
            });
        }
        return list;
    }

    private List<SidebarPeerItem> BuildConversationPeers()
    {
        var trustedFps = new HashSet<string>(_engine.Trusted.Select(t => t.Fingerprint), StringComparer.OrdinalIgnoreCase);
        var onlineByKey = new Dictionary<string, Device>(StringComparer.OrdinalIgnoreCase);
        foreach (var d in _engine.Devices)
            onlineByKey[KeyFor(d)] = d;

        var latestByKey = new Dictionary<string, HistoryItem>(StringComparer.OrdinalIgnoreCase);
        foreach (var h in _engine.History)
        {
            var k = KeyFor(h.Peer);
            if (!latestByKey.TryGetValue(k, out var existing) || h.CreatedAt > existing.CreatedAt)
                latestByKey[k] = h;
        }

        var keys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var k in onlineByKey.Keys) keys.Add(k);
        foreach (var k in latestByKey.Keys) keys.Add(k);

        var rows = new List<(SidebarPeerItem Item, DateTime SortTime, bool Online)>();
        foreach (var key in keys)
        {
            onlineByKey.TryGetValue(key, out var online);
            latestByKey.TryGetValue(key, out var latest);
            var peer = online ?? latest!.Peer;
            var subtitle = latest is not null
                ? Summarize(latest)
                : (online is not null ? (online.Host ?? "在线") : "离线");
            var timeText = latest is not null ? latest.CreatedAt.ToString("HH:mm") : "";

            rows.Add((new SidebarPeerItem
            {
                Key = key,
                Id = peer.Id,
                Fingerprint = peer.Fingerprint,
                Name = peer.Name,
                Initials = EngineProjection.Initials(peer.Name),
                ColorHex = EngineProjection.ColorFromId(peer.Id),
                Kind = ToKind(peer.Os),
                Subtitle = subtitle,
                TimeText = timeText,
                IsOnline = online is not null,
                IsTrusted = !string.IsNullOrEmpty(peer.Fingerprint) && trustedFps.Contains(peer.Fingerprint),
                ViaVpn = online?.ViaVpn ?? false,
                IsSelected = Section == ShellSection.Chat && string.Equals(key, SelectedPeerKey, StringComparison.OrdinalIgnoreCase),
            }, latest?.CreatedAt ?? DateTime.MinValue, online is not null));
        }

        return rows
            .OrderByDescending(r => r.SortTime)
            .ThenByDescending(r => r.Online)
            .ThenBy(r => r.Item.Name, StringComparer.OrdinalIgnoreCase)
            .Select(r => r.Item)
            .ToList();
    }

    private static string Summarize(HistoryItem h) => h.Kind switch
    {
        HistoryKind.Text t => t.Content.Replace('\r', ' ').Replace('\n', ' ').Trim(),
        HistoryKind.File f => $"[文件] {f.Name}",
        _ => "",
    };

    private static MockKind ToKind(DeviceOS os) => os switch
    {
        DeviceOS.Macos => MockKind.Mac,
        DeviceOS.Windows => MockKind.Win,
        DeviceOS.Ios => MockKind.Ios,
        DeviceOS.Android => MockKind.Android,
        _ => MockKind.Linux,
    };
}
