using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Collections.Specialized;
using System.Linq;
using System.Threading.Tasks;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using MeshDrop.Mock;
using MeshDrop.Models;
using MeshDrop.Transport;
using Microsoft.UI.Xaml;
using Windows.Storage;
using Windows.Storage.Pickers;

namespace MeshDrop.ViewModels;

public sealed class ConversationPeerOption
{
    public string Id { get; set; } = "";
    public string Fingerprint { get; set; } = "";
    public string Name { get; set; } = "";
    public bool IsOnline { get; set; }
    public bool IsTrusted { get; set; }
    public string StatusLabel => IsOnline ? "在线" : "离线";
}

public sealed partial class ChatViewModel : ObservableObject
{
    private const int PageSize = 40;

    private readonly ShareEngine _engine = ShareEngine.Shared;
    private readonly List<HistoryItem> _peerHistoryAsc = new();
    private int _windowStartIndex;
    private string _loadedPeerKey = "";

    [ObservableProperty]
    private string _peerId = "";

    [ObservableProperty]
    private string _peerFingerprint = "";

    [ObservableProperty]
    private string _peerDisplayName = "—";

    [ObservableProperty]
    private string _peerSubtitle = I18n.T("chat.noPeer");

    [ObservableProperty]
    private string _draft = "";

    [ObservableProperty]
    private string _peerInitials = "—";

    [ObservableProperty]
    private string _peerColorHex = "#9AD0FF";

    [ObservableProperty]
    private bool _isPeerOnline;

    [ObservableProperty]
    private bool _isPeerTrusted;

    [ObservableProperty]
    private string _peerHumanFingerprint = "";

    [ObservableProperty]
    private bool _pairingInFlight;

    public ObservableCollection<MockDevice> Devices { get; }
    public ObservableCollection<MockMessage> Messages { get; } = new();

    /// <summary>会话初次切换完成加载时触发一次，用于直接无动画滚到底部。</summary>
    public event EventHandler? ConversationReloaded;

    /// <summary>当前会话新增一条消息时触发，用于平滑跟底。</summary>
    public event EventHandler? NewMessageAppended;

    public bool HasOlderMessages => _windowStartIndex > 0;
    public Visibility LoadOlderVisibility => _windowStartIndex > 0 ? Visibility.Visible : Visibility.Collapsed;
    public string LoadOlderLabel => _windowStartIndex > 0 ? $"加载更早消息（还有 {_windowStartIndex} 条）" : "";

    /// <summary>当前对话在实时在线列表中的设备实例；对端离线时为 null。</summary>
    public Device? CurrentOnlinePeer
    {
        get
        {
            if (!string.IsNullOrEmpty(PeerFingerprint))
            {
                var byFp = _engine.Devices.FirstOrDefault(d =>
                    string.Equals(d.Fingerprint, PeerFingerprint, StringComparison.OrdinalIgnoreCase));
                if (byFp is not null) return byFp;
            }
            if (!string.IsNullOrEmpty(PeerId))
            {
                return _engine.Devices.FirstOrDefault(d =>
                    string.Equals(d.Id, PeerId, StringComparison.OrdinalIgnoreCase));
            }
            return null;
        }
    }

    public bool HasConversation => !string.IsNullOrEmpty(PeerId) || !string.IsNullOrEmpty(PeerFingerprint);

    /// <summary>是否允许发送（仅当对端当前在线时允许发送，离线会话可只读查阅历史）。</summary>
    public bool HasPeer => CurrentOnlinePeer is not null;

    public Visibility TrustedBadgeVisibility => IsPeerTrusted ? Visibility.Visible : Visibility.Collapsed;
    public Visibility UntrustedBannerVisibility => (IsPeerOnline && !IsPeerTrusted) ? Visibility.Visible : Visibility.Collapsed;
    public Visibility OnlineRingVisibility => IsPeerOnline ? Visibility.Visible : Visibility.Collapsed;
    public Visibility EmptyMessagesVisibility => _peerHistoryAsc.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    public string EmptyMessagesText => !HasConversation
        ? "在左侧选择一台设备开始会话"
        : (IsPeerOnline ? $"尚未与 {PeerDisplayName} 交换过消息或文件" : $"{PeerDisplayName} 当前离线");

    public string DropOverlayText
    {
        get
        {
            var name = string.IsNullOrEmpty(PeerDisplayName) ? I18n.T("chat.peerFallback") : PeerDisplayName;
            return I18n.T("chat.dropOverlayFormat", name);
        }
    }

    public ChatViewModel()
    {
        Devices = new ProjectedCollection<Device, MockDevice>(_engine.Devices, d => d.ToMock());
        Devices.CollectionChanged += OnDevicesChanged;
        _engine.Trusted.CollectionChanged += (_, _) => RefreshPeerMeta();
        _engine.History.CollectionChanged += OnEngineHistoryChanged;

        EnsureDefaultPeer();
    }

    public void SelectPeer(string peerId, string? fingerprint = null)
    {
        var online = _engine.Devices.FirstOrDefault(d =>
            (!string.IsNullOrEmpty(fingerprint) && string.Equals(d.Fingerprint, fingerprint, StringComparison.OrdinalIgnoreCase))
            || (!string.IsNullOrEmpty(peerId) && string.Equals(d.Id, peerId, StringComparison.OrdinalIgnoreCase)));

        var targetFp = online?.Fingerprint ?? fingerprint ?? "";
        if (string.IsNullOrEmpty(targetFp) && !string.IsNullOrEmpty(peerId))
        {
            targetFp = _engine.History.FirstOrDefault(h =>
                string.Equals(h.Peer.Id, peerId, StringComparison.OrdinalIgnoreCase))?.Peer.Fingerprint ?? "";
        }

        var resolvedId = online?.Id ?? peerId ?? "";
        var nextKey = ShellViewModel.KeyFor(resolvedId, targetFp);

        // 若目标会话未变，仅刷新头部在线状态，绝不清空重建消息流
        if (string.Equals(_loadedPeerKey, nextKey, StringComparison.OrdinalIgnoreCase) && HasConversation)
        {
            PeerFingerprint = targetFp;
            PeerId = resolvedId;
            RefreshPeerMeta();
            return;
        }

        _loadedPeerKey = nextKey;
        PeerFingerprint = targetFp;
        PeerId = resolvedId;
        RefreshPeerMeta();
        ReloadConversationMessages();
    }

    /// <summary>向上滚动到顶或点击加载按钮时，按页向前追加更早消息，不重绘已有气泡。</summary>
    public int LoadOlderMessages()
    {
        if (_windowStartIndex <= 0) return 0;
        var newStart = Math.Max(0, _windowStartIndex - PageSize);
        var count = _windowStartIndex - newStart;
        for (var i = _windowStartIndex - 1; i >= newStart; i--)
        {
            Messages.Insert(0, _peerHistoryAsc[i].ToMessage());
        }
        _windowStartIndex = newStart;
        NotifyOlderWindowProps();
        return count;
    }

    private void ReloadConversationMessages()
    {
        _peerHistoryAsc.Clear();
        if (HasConversation)
        {
            foreach (var h in _engine.History)
            {
                if (MatchesCurrentPeer(h))
                    _peerHistoryAsc.Add(h);
            }
            _peerHistoryAsc.Sort(static (a, b) => a.CreatedAt.CompareTo(b.CreatedAt));
        }

        _windowStartIndex = Math.Max(0, _peerHistoryAsc.Count - PageSize);

        Messages.Clear();
        for (var i = _windowStartIndex; i < _peerHistoryAsc.Count; i++)
        {
            Messages.Add(_peerHistoryAsc[i].ToMessage());
        }

        NotifyOlderWindowProps();
        OnPropertyChanged(nameof(EmptyMessagesVisibility));
        OnPropertyChanged(nameof(EmptyMessagesText));
        ConversationReloaded?.Invoke(this, EventArgs.Empty);
    }

    private void NotifyOlderWindowProps()
    {
        OnPropertyChanged(nameof(HasOlderMessages));
        OnPropertyChanged(nameof(LoadOlderVisibility));
        OnPropertyChanged(nameof(LoadOlderLabel));
    }

    private void OnEngineHistoryChanged(object? sender, NotifyCollectionChangedEventArgs e)
    {
        if (!HasConversation)
        {
            EnsureDefaultPeer();
            return;
        }

        switch (e.Action)
        {
            case NotifyCollectionChangedAction.Add:
                if (e.NewItems is null) break;
                foreach (HistoryItem added in e.NewItems)
                {
                    if (!MatchesCurrentPeer(added)) continue;
                    _peerHistoryAsc.Add(added);
                    Messages.Add(added.ToMessage());
                    OnPropertyChanged(nameof(EmptyMessagesVisibility));
                    NewMessageAppended?.Invoke(this, EventArgs.Empty);
                }
                break;

            case NotifyCollectionChangedAction.Replace:
                if (e.NewItems is null) break;
                foreach (HistoryItem updated in e.NewItems)
                {
                    if (!MatchesCurrentPeer(updated)) continue;
                    var idStr = updated.Id.ToString();
                    for (var i = _peerHistoryAsc.Count - 1; i >= 0; i--)
                    {
                        if (_peerHistoryAsc[i].Id == updated.Id)
                        {
                            _peerHistoryAsc[i] = updated;
                            break;
                        }
                    }
                    for (var i = Messages.Count - 1; i >= 0; i--)
                    {
                        if (string.Equals(Messages[i].Id, idStr, StringComparison.Ordinal))
                        {
                            Messages[i] = updated.ToMessage();
                            break;
                        }
                    }
                }
                break;

            case NotifyCollectionChangedAction.Remove:
                if (e.OldItems is null) break;
                foreach (HistoryItem removed in e.OldItems)
                {
                    var idStr = removed.Id.ToString();
                    var ascIdx = _peerHistoryAsc.FindIndex(h => h.Id == removed.Id);
                    if (ascIdx >= 0)
                    {
                        _peerHistoryAsc.RemoveAt(ascIdx);
                        if (ascIdx < _windowStartIndex)
                        {
                            _windowStartIndex = Math.Max(0, _windowStartIndex - 1);
                            NotifyOlderWindowProps();
                        }
                    }
                    for (var i = Messages.Count - 1; i >= 0; i--)
                    {
                        if (string.Equals(Messages[i].Id, idStr, StringComparison.Ordinal))
                        {
                            Messages.RemoveAt(i);
                            break;
                        }
                    }
                }
                OnPropertyChanged(nameof(EmptyMessagesVisibility));
                break;

            case NotifyCollectionChangedAction.Reset:
                ReloadConversationMessages();
                break;
        }
    }

    public List<ConversationPeerOption> GetAvailablePeers()
    {
        var trustedFps = new HashSet<string>(_engine.Trusted.Select(t => t.Fingerprint), StringComparer.OrdinalIgnoreCase);
        var onlineByKey = new Dictionary<string, Device>(StringComparer.OrdinalIgnoreCase);
        foreach (var d in _engine.Devices)
            onlineByKey[ShellViewModel.KeyFor(d)] = d;

        var latestByKey = new Dictionary<string, HistoryItem>(StringComparer.OrdinalIgnoreCase);
        foreach (var h in _engine.History)
        {
            var k = ShellViewModel.KeyFor(h.Peer);
            if (!latestByKey.TryGetValue(k, out var existing) || h.CreatedAt > existing.CreatedAt)
                latestByKey[k] = h;
        }

        var keys = new HashSet<string>(StringComparer.OrdinalIgnoreCase);
        foreach (var k in onlineByKey.Keys) keys.Add(k);
        foreach (var k in latestByKey.Keys) keys.Add(k);

        var rows = new List<(ConversationPeerOption Opt, DateTime SortTime)>();
        foreach (var k in keys)
        {
            onlineByKey.TryGetValue(k, out var online);
            latestByKey.TryGetValue(k, out var latest);
            var peer = online ?? latest!.Peer;
            rows.Add((new ConversationPeerOption
            {
                Id = peer.Id,
                Fingerprint = peer.Fingerprint,
                Name = peer.Name,
                IsOnline = online is not null,
                IsTrusted = !string.IsNullOrEmpty(peer.Fingerprint) && trustedFps.Contains(peer.Fingerprint),
            }, latest?.CreatedAt ?? DateTime.MinValue));
        }

        return rows
            .OrderByDescending(r => r.Opt.IsOnline)
            .ThenByDescending(r => r.SortTime)
            .ThenBy(r => r.Opt.Name, StringComparer.OrdinalIgnoreCase)
            .Select(r => r.Opt)
            .ToList();
    }

    private bool MatchesCurrentPeer(HistoryItem h)
    {
        if (!HasConversation) return false;
        if (!string.IsNullOrEmpty(PeerFingerprint) && !string.IsNullOrEmpty(h.Peer.Fingerprint))
            return string.Equals(h.Peer.Fingerprint, PeerFingerprint, StringComparison.OrdinalIgnoreCase);
        if (!string.IsNullOrEmpty(PeerId))
            return string.Equals(h.Peer.Id, PeerId, StringComparison.OrdinalIgnoreCase);
        return false;
    }

    private void EnsureDefaultPeer()
    {
        if (HasConversation) return;
        if (_engine.Devices.FirstOrDefault() is { } firstOnline)
        {
            SelectPeer(firstOnline.Id, firstOnline.Fingerprint);
            return;
        }
        var latestHistory = _engine.History.OrderByDescending(h => h.CreatedAt).FirstOrDefault();
        if (latestHistory is not null)
        {
            SelectPeer(latestHistory.Peer.Id, latestHistory.Peer.Fingerprint);
        }
    }

    public bool SendText(string content)
    {
        var text = (content ?? "").Trim();
        if (string.IsNullOrEmpty(text)) return false;
        if (CurrentOnlinePeer is not { } peer) return false;
        _engine.SendText(peer, text);
        return true;
    }

    private void RefreshPeerMeta()
    {
        var online = CurrentOnlinePeer;
        if (online is not null)
        {
            if (!string.Equals(PeerFingerprint, online.Fingerprint, StringComparison.Ordinal))
                PeerFingerprint = online.Fingerprint;
            PeerDisplayName = online.Name;
            var route = online.ViaVpn ? "VPN" : "LAN";
            PeerSubtitle = $"{online.Os.ToRaw()} · {online.Host ?? "—"} · {route}";
            PeerInitials = EngineProjection.Initials(online.Name);
            PeerColorHex = EngineProjection.ColorFromId(online.Id);
            PeerHumanFingerprint = online.HumanFingerprint;
            IsPeerOnline = true;
            IsPeerTrusted = !string.IsNullOrEmpty(online.Fingerprint) && _engine.Trusted.Any(t =>
                string.Equals(t.Fingerprint, online.Fingerprint, StringComparison.OrdinalIgnoreCase));
        }
        else if (HasConversation)
        {
            var histPeer = _peerHistoryAsc.Count > 0
                ? _peerHistoryAsc[^1].Peer
                : _engine.History.OrderByDescending(h => h.CreatedAt).FirstOrDefault(MatchesCurrentPeer)?.Peer;
            if (histPeer is not null)
            {
                PeerDisplayName = histPeer.Name;
                PeerSubtitle = $"{histPeer.Os.ToRaw()} · 离线（仅查看历史记录）";
                PeerInitials = EngineProjection.Initials(histPeer.Name);
                PeerColorHex = EngineProjection.ColorFromId(histPeer.Id);
                PeerHumanFingerprint = histPeer.HumanFingerprint;
                IsPeerOnline = false;
                IsPeerTrusted = !string.IsNullOrEmpty(histPeer.Fingerprint) && _engine.Trusted.Any(t =>
                    string.Equals(t.Fingerprint, histPeer.Fingerprint, StringComparison.OrdinalIgnoreCase));
            }
            else
            {
                PeerDisplayName = "—";
                PeerSubtitle = I18n.T("chat.noPeer");
                PeerInitials = "—";
                PeerColorHex = "#9AD0FF";
                PeerHumanFingerprint = "";
                IsPeerOnline = false;
                IsPeerTrusted = false;
            }
        }
        else
        {
            PeerDisplayName = "—";
            PeerSubtitle = I18n.T("chat.noPeer");
            PeerInitials = "—";
            PeerColorHex = "#9AD0FF";
            PeerHumanFingerprint = "";
            IsPeerOnline = false;
            IsPeerTrusted = false;
        }

        OnPropertyChanged(nameof(HasPeer));
        OnPropertyChanged(nameof(HasConversation));
        OnPropertyChanged(nameof(TrustedBadgeVisibility));
        OnPropertyChanged(nameof(UntrustedBannerVisibility));
        OnPropertyChanged(nameof(OnlineRingVisibility));
        OnPropertyChanged(nameof(DropOverlayText));
        OnPropertyChanged(nameof(EmptyMessagesVisibility));
        OnPropertyChanged(nameof(EmptyMessagesText));
    }

    [RelayCommand]
    private async Task RequestPairingAsync()
    {
        if (PairingInFlight || CurrentOnlinePeer is not { } peer) return;
        PairingInFlight = true;
        try
        {
            await _engine.RequestPairingAsync(peer);
        }
        finally
        {
            PairingInFlight = false;
            RefreshPeerMeta();
        }
    }

    [RelayCommand]
    private void SendText()
    {
        var content = (Draft ?? "").Trim();
        if (content.Length == 0) return;
        if (CurrentOnlinePeer is not { } peer) return;
        _engine.SendText(peer, content);
        Draft = "";
    }

    [RelayCommand]
    private async Task PickAndSendFileAsync()
    {
        if (CurrentOnlinePeer is not { } peer) return;
        if (App.MainWindow is not { } window) return;

        var picker = new FileOpenPicker { SuggestedStartLocation = PickerLocationId.DocumentsLibrary };
        foreach (var ext in new[]
        {
            "*",
            ".png", ".jpg", ".jpeg", ".gif", ".webp",
            ".mp4", ".mov", ".mkv", ".webm",
            ".m4a", ".mp3", ".wav", ".ogg", ".flac",
            ".pdf", ".md", ".txt",
        })
        {
            picker.FileTypeFilter.Add(ext);
        }

        var hwnd = WinRT.Interop.WindowNative.GetWindowHandle(window);
        WinRT.Interop.InitializeWithWindow.Initialize(picker, hwnd);

        StorageFile? file;
        try { file = await picker.PickSingleFileAsync(); }
        catch { return; }
        if (file is null) return;
        _engine.SendFile(peer, file.Path);
    }

    public void SendDroppedFile(string path)
    {
        if (CurrentOnlinePeer is not { } peer) return;
        if (string.IsNullOrEmpty(path) || !System.IO.File.Exists(path)) return;
        _engine.SendFile(peer, path);
    }

    private void OnDevicesChanged(object? sender, NotifyCollectionChangedEventArgs e)
    {
        if (!HasConversation)
            EnsureDefaultPeer();
        else
            RefreshPeerMeta();
    }
}
