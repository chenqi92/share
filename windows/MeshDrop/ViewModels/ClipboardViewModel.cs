using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using CommunityToolkit.Mvvm.ComponentModel;
using CommunityToolkit.Mvvm.Input;
using MeshDrop.Mock;
using MeshDrop.Models;
using MeshDrop.Transport;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.ApplicationModel.DataTransfer;
using Windows.Graphics.Imaging;
using Windows.Storage;
using Windows.Storage.Streams;

namespace MeshDrop.ViewModels;

public sealed partial class LocalClipboardHistoryItem : ObservableObject
{
    private readonly Action _onSelectionChanged;

    public string Id { get; }
    public string Kind { get; }
    public string PreviewText { get; }
    public string TimeText { get; }
    public BitmapImage? ImagePreview { get; }
    public RandomAccessStreamReference? BitmapRef { get; }
    public IReadOnlyList<string>? FilePaths { get; }

    [ObservableProperty]
    private bool _isSelected;

    public string KindLabel => Kind switch
    {
        "link" => "LINK",
        "code" => "CODE",
        "image" => "IMAGE",
        "file" => "FILE",
        _ => "TEXT",
    };

    public ChipToneName KindTone => Kind switch
    {
        "link" => ChipToneName.Lime,
        "code" => ChipToneName.Sky,
        "image" => ChipToneName.Flame,
        "file" => ChipToneName.Lime,
        _ => ChipToneName.Outline,
    };

    public Visibility ImageVisibility => ImagePreview is not null ? Visibility.Visible : Visibility.Collapsed;
    public Visibility TextVisibility => !string.IsNullOrEmpty(PreviewText) ? Visibility.Visible : Visibility.Collapsed;

    public LocalClipboardHistoryItem(
        string id,
        string kind,
        string previewText,
        string timeText,
        Action onSelectionChanged,
        BitmapImage? imagePreview = null,
        RandomAccessStreamReference? bitmapRef = null,
        IReadOnlyList<string>? filePaths = null)
    {
        Id = id;
        Kind = kind;
        PreviewText = previewText;
        TimeText = timeText;
        _onSelectionChanged = onSelectionChanged;
        ImagePreview = imagePreview;
        BitmapRef = bitmapRef;
        FilePaths = filePaths;
    }

    partial void OnIsSelectedChanged(bool value) => _onSelectionChanged();
}

/// <summary>
/// 剪贴板页 VM：按需读取 Windows 系统剪贴板全部历史（Win+V），
/// 对历史条目按 ID 缓存、对截图仅解码轻量缩略图并在实际发送时才编码 PNG，彻底消除切页与后台卡顿。
/// </summary>
public sealed partial class ClipboardViewModel : ObservableObject
{
    private readonly ShareEngine _engine = ShareEngine.Shared;
    private readonly Dictionary<string, LocalClipboardHistoryItem> _parsedHistoryCache = new(StringComparer.Ordinal);
    private bool _isRefreshing;

    public ObservableCollection<ClipboardEntry> Inbox => _engine.ClipboardInbox;
    public ObservableCollection<MockDevice> Devices { get; }
    public ObservableCollection<LocalClipboardHistoryItem> LocalHistory { get; } = new();

    [ObservableProperty]
    private string _selectedDeviceId = "";

    [ObservableProperty]
    private string _draft = "";

    [ObservableProperty]
    private bool _isSystemHistoryEnabled = true;

    [ObservableProperty]
    private string _statusMessage = "";

    public string InboxLabel => I18n.T("clipboard.inboxLabelFormat", Inbox.Count);
    public string LocalHistoryLabel => $"本机剪贴板历史 · {LocalHistory.Count}";
    public int SelectedCount => LocalHistory.Count(i => i.IsSelected);
    public bool HasOnlineDevice => _engine.Devices.Count > 0;
    public bool CanSendSelected => HasOnlineDevice && SelectedCount > 0;
    public string SendSelectedLabel => SelectedCount > 0 ? $"发送已选 ({SelectedCount})" : "发送已选";
    public Visibility HistoryDisabledBannerVisibility => IsSystemHistoryEnabled ? Visibility.Collapsed : Visibility.Visible;
    public Visibility LocalHistoryEmptyVisibility => LocalHistory.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    public Visibility InboxEmptyVisibility => Inbox.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    public Visibility StatusMessageVisibility => string.IsNullOrEmpty(StatusMessage) ? Visibility.Collapsed : Visibility.Visible;

    public ClipboardViewModel()
    {
        Devices = new ProjectedCollection<Device, MockDevice>(_engine.Devices, d => d.ToMock());
        if (_engine.Devices.FirstOrDefault() is { } first) SelectedDeviceId = first.Id;

        _engine.Devices.CollectionChanged += (_, _) =>
        {
            if ((string.IsNullOrEmpty(SelectedDeviceId) || !_engine.Devices.Any(d => d.Id == SelectedDeviceId))
                && _engine.Devices.FirstOrDefault() is { } dev)
            {
                SelectedDeviceId = dev.Id;
            }
            OnPropertyChanged(nameof(HasOnlineDevice));
            OnPropertyChanged(nameof(CanSendSelected));
        };
        Inbox.CollectionChanged += (_, _) =>
        {
            OnPropertyChanged(nameof(InboxLabel));
            OnPropertyChanged(nameof(InboxEmptyVisibility));
        };
        LocalHistory.CollectionChanged += (_, _) =>
        {
            OnPropertyChanged(nameof(LocalHistoryLabel));
            OnPropertyChanged(nameof(LocalHistoryEmptyVisibility));
            NotifySelectionState();
        };
    }

    partial void OnIsSystemHistoryEnabledChanged(bool value) =>
        OnPropertyChanged(nameof(HistoryDisabledBannerVisibility));

    partial void OnStatusMessageChanged(string value) =>
        OnPropertyChanged(nameof(StatusMessageVisibility));

    private void NotifySelectionState()
    {
        OnPropertyChanged(nameof(SelectedCount));
        OnPropertyChanged(nameof(CanSendSelected));
        OnPropertyChanged(nameof(SendSelectedLabel));
    }

    [RelayCommand]
    public async Task RefreshHistoryAsync()
    {
        if (_isRefreshing) return;
        _isRefreshing = true;
        try
        {
            var prevSelected = new HashSet<string>(
                LocalHistory.Where(x => x.IsSelected).Select(x => x.Id),
                StringComparer.Ordinal);

            var items = new List<LocalClipboardHistoryItem>();
            var seenTexts = new HashSet<string>(StringComparer.Ordinal);
            bool historyEnabled = false;
            try { historyEnabled = Clipboard.IsHistoryEnabled(); } catch { }
            IsSystemHistoryEnabled = historyEnabled;

            // 1. 当前剪贴板最新项
            try
            {
                var curView = Clipboard.GetContent();
                if (curView is not null)
                {
                    var curItem = await ParsePackageAsync("current", curView, DateTime.Now);
                    if (curItem is not null)
                    {
                        if (curItem.Kind is "text" or "link" or "code")
                            seenTexts.Add(curItem.PreviewText);
                        curItem.IsSelected = prevSelected.Contains(curItem.Id);
                        items.Add(curItem);
                    }
                }
            }
            catch { }

            // 2. 系统剪贴板历史（按 hist.Id 命中缓存，避免重复解码截图）
            if (historyEnabled)
            {
                try
                {
                    var result = await Clipboard.GetHistoryItemsAsync();
                    if (result.Status == ClipboardHistoryItemsResultStatus.Success && result.Items is not null)
                    {
                        var liveIds = new HashSet<string>(StringComparer.Ordinal);
                        foreach (var hist in result.Items)
                        {
                            liveIds.Add(hist.Id);
                            if (!_parsedHistoryCache.TryGetValue(hist.Id, out var parsed))
                            {
                                parsed = await ParsePackageAsync(hist.Id, hist.Content, hist.Timestamp.LocalDateTime);
                                if (parsed is not null)
                                    _parsedHistoryCache[hist.Id] = parsed;
                            }
                            if (parsed is null) continue;

                            if (parsed.Kind is "text" or "link" or "code" && seenTexts.Contains(parsed.PreviewText))
                            {
                                if (items.Count > 0 && items[0].Id == "current" && items[0].PreviewText == parsed.PreviewText)
                                {
                                    parsed.IsSelected = prevSelected.Contains(parsed.Id) || prevSelected.Contains("current");
                                    items[0] = parsed;
                                }
                                continue;
                            }
                            if (parsed.Kind is "text" or "link" or "code")
                                seenTexts.Add(parsed.PreviewText);
                            parsed.IsSelected = prevSelected.Contains(parsed.Id);
                            items.Add(parsed);
                        }

                        if (_parsedHistoryCache.Count > 48)
                        {
                            var stale = _parsedHistoryCache.Keys.Where(k => !liveIds.Contains(k)).ToList();
                            foreach (var k in stale) _parsedHistoryCache.Remove(k);
                        }
                    }
                }
                catch { }
            }

            // 原地比对，若顺序与条目 ID 未变则不触发 Clear 重闪界面
            bool sameSequence = LocalHistory.Count == items.Count;
            if (sameSequence)
            {
                for (var i = 0; i < items.Count; i++)
                {
                    if (!ReferenceEquals(LocalHistory[i], items[i]))
                    {
                        sameSequence = false;
                        break;
                    }
                }
            }

            if (!sameSequence)
            {
                LocalHistory.Clear();
                foreach (var it in items)
                    LocalHistory.Add(it);
            }
        }
        finally
        {
            _isRefreshing = false;
            NotifySelectionState();
        }
    }

    private async Task<LocalClipboardHistoryItem?> ParsePackageAsync(string id, DataPackageView view, DateTime timestamp)
    {
        var timeText = timestamp.ToString("HH:mm:ss");
        try
        {
            if (view.Contains(StandardDataFormats.StorageItems))
            {
                var files = (await view.GetStorageItemsAsync())
                    .OfType<StorageFile>()
                    .Where(f => !string.IsNullOrEmpty(f.Path))
                    .Select(f => f.Path)
                    .ToList();
                if (files.Count > 0)
                {
                    var summary = files.Count == 1
                        ? Path.GetFileName(files[0])
                        : $"{Path.GetFileName(files[0])} 等 {files.Count} 个文件";
                    return new LocalClipboardHistoryItem(id, "file", summary, timeText, NotifySelectionState, filePaths: files);
                }
            }

            if (view.Contains(StandardDataFormats.Text))
            {
                var text = (await view.GetTextAsync()) ?? "";
                if (!string.IsNullOrWhiteSpace(text))
                {
                    var kind = ShareEngine.ClipKind(text);
                    return new LocalClipboardHistoryItem(id, kind, text, timeText, NotifySelectionState);
                }
            }

            if (view.Contains(StandardDataFormats.WebLink))
            {
                var uri = await view.GetWebLinkAsync();
                if (uri is not null)
                    return new LocalClipboardHistoryItem(id, "link", uri.ToString(), timeText, NotifySelectionState);
            }

            if (view.Contains(StandardDataFormats.Bitmap))
            {
                // 仅解码 320px 轻量预览缩略图，延迟到实际点击发送时再编码 PNG！
                var bmpRef = await view.GetBitmapAsync();
                using IRandomAccessStreamWithContentType inStream = await bmpRef.OpenReadAsync();
                var img = new BitmapImage { DecodePixelWidth = 320 };
                await img.SetSourceAsync(inStream);
                return new LocalClipboardHistoryItem(id, "image", "剪贴板截图", timeText, NotifySelectionState, img, bmpRef);
            }
        }
        catch { }
        return null;
    }

    private Device? ResolveTargetDevice() =>
        _engine.Devices.FirstOrDefault(d => d.Id == SelectedDeviceId) ?? _engine.Devices.FirstOrDefault();

    public async Task SendItemAsync(LocalClipboardHistoryItem item)
    {
        var dev = ResolveTargetDevice();
        if (dev is null)
        {
            StatusMessage = "暂无在线设备可发送";
            return;
        }
        await SendItemToDeviceAsync(dev, item);
        StatusMessage = $"已发送到 {dev.Name}";
    }

    [RelayCommand]
    private async Task SendSelectedAsync()
    {
        var dev = ResolveTargetDevice();
        if (dev is null)
        {
            StatusMessage = "暂无在线设备可发送";
            return;
        }
        var chosen = LocalHistory.Where(i => i.IsSelected).ToList();
        if (chosen.Count == 0) return;
        foreach (var item in chosen)
        {
            await SendItemToDeviceAsync(dev, item);
            item.IsSelected = false;
        }
        StatusMessage = $"已向 {dev.Name} 发送 {chosen.Count} 条剪贴板记录";
    }

    [RelayCommand]
    private void ToggleSelectAll()
    {
        var allSelected = LocalHistory.Count > 0 && LocalHistory.All(i => i.IsSelected);
        foreach (var item in LocalHistory)
            item.IsSelected = !allSelected;
    }

    private async Task SendItemToDeviceAsync(Device dev, LocalClipboardHistoryItem item)
    {
        if (item.FilePaths is { Count: > 0 })
        {
            foreach (var p in item.FilePaths)
            {
                if (File.Exists(p)) _engine.SendFile(dev, p);
            }
            return;
        }
        if (item.BitmapRef is not null)
        {
            var tempDir = Path.Combine(Path.GetTempPath(), "MeshDrop");
            Directory.CreateDirectory(tempDir);
            var outPath = Path.Combine(tempDir, $"Clipboard_{DateTime.Now:yyyyMMdd_HHmmss_fff}.png");

            using IRandomAccessStreamWithContentType inStream = await item.BitmapRef.OpenReadAsync();
            var decoder = await BitmapDecoder.CreateAsync(inStream);
            using var softBmp = await decoder.GetSoftwareBitmapAsync(
                BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied);
            var folder = await StorageFolder.GetFolderFromPathAsync(tempDir);
            var outFile = await folder.CreateFileAsync(
                Path.GetFileName(outPath),
                CreationCollisionOption.GenerateUniqueName);
            using (IRandomAccessStream outStream = await outFile.OpenAsync(FileAccessMode.ReadWrite))
            {
                var encoder = await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId, outStream);
                encoder.SetSoftwareBitmap(softBmp);
                await encoder.FlushAsync();
            }
            _engine.SendFile(dev, outFile.Path);
            return;
        }
        var text = (item.PreviewText ?? "").Trim();
        if (text.Length > 0)
            _engine.PushClipboard(dev, text, ShareEngine.ClipKind(text));
    }

    [RelayCommand]
    private void Push()
    {
        var content = (Draft ?? "").Trim();
        if (content.Length == 0) return;
        var dev = ResolveTargetDevice();
        if (dev is null)
        {
            StatusMessage = "暂无在线设备可发送";
            return;
        }
        _engine.PushClipboard(dev, content, ShareEngine.ClipKind(content));
        Draft = "";
        StatusMessage = $"已推送文本至 {dev.Name}";
    }

    public void ForwardInboxContent(string content)
    {
        var text = (content ?? "").Trim();
        if (text.Length == 0) return;
        var dev = ResolveTargetDevice();
        if (dev is null) return;
        _engine.PushClipboard(dev, text, ShareEngine.ClipKind(text));
        StatusMessage = $"已转发至 {dev.Name}";
    }
}
