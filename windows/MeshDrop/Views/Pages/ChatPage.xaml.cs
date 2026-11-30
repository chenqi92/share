using System;
using System.IO;
using System.Linq;
using System.Threading.Tasks;
using MeshDrop.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.ApplicationModel.DataTransfer;
using Windows.Graphics.Imaging;
using Windows.Storage;
using Windows.Storage.Streams;
using Windows.System;

namespace MeshDrop.Views.Pages;

public sealed partial class ChatPage : UserControl
{
    public ChatViewModel ViewModel { get; }
    public event EventHandler<(string PeerId, string Fingerprint)>? PeerSwitched;

    public ChatPage()
    {
        ViewModel = new ChatViewModel();
        InitializeComponent();
        PlaintextChip.Text = I18n.T("chat.chipPlaintext");
        ToolTipService.SetToolTip(AttachFileBtn, I18n.T("chat.addFile"));
        ToolTipService.SetToolTip(PasteBtn, I18n.T("chat.pasteTip"));
        ToolTipService.SetToolTip(EmojiBtn, I18n.T("chat.emojiTip"));
        PopulateEmojiGrid();

        ViewModel.ConversationReloaded += (_, _) =>
        {
            _followLatest = true;
            QueueScrollToLatest();
        };
        ViewModel.NewMessageAppended += (_, _) =>
        {
            if (_followLatest) QueueScrollToLatest();
        };
        Loaded += OnPageLoaded;
    }

    private ScrollViewer? _messagesScroller;
    private bool _followLatest = true;
    private bool _scrollQueued;
    private bool _loadingOlder;

    private void OnPageLoaded(object sender, RoutedEventArgs e)
    {
        EnsureScrollerHooked();
        QueueScrollToLatest();
    }

    private ScrollViewer? EnsureScrollerHooked()
    {
        if (_messagesScroller is not null) return _messagesScroller;
        _messagesScroller = FindDescendantScrollViewer(MessagesList);
        if (_messagesScroller is not null)
            _messagesScroller.ViewChanged += OnMessagesViewChanged;
        return _messagesScroller;
    }

    private static ScrollViewer? FindDescendantScrollViewer(DependencyObject root)
    {
        var count = Microsoft.UI.Xaml.Media.VisualTreeHelper.GetChildrenCount(root);
        for (var i = 0; i < count; i++)
        {
            var child = Microsoft.UI.Xaml.Media.VisualTreeHelper.GetChild(root, i);
            if (child is ScrollViewer sv) return sv;
            var nested = FindDescendantScrollViewer(child);
            if (nested is not null) return nested;
        }
        return null;
    }

    private void PopulateEmojiGrid()
    {
        string[] emojis =
        [
            "😀", "😄", "🥳", "😎", "🤔", "🙌", "👍", "👏",
            "❤️", "🔥", "✨", "🎉", "✅", "🚀", "💡", "📎",
            "😂", "🥹", "🤝", "🙏", "👀", "💯", "⚡", "❄️",
        ];
        for (var c = 0; c < 8; c++)
            EmojiGrid.ColumnDefinitions.Add(new ColumnDefinition { Width = GridLength.Auto });
        for (var r = 0; r < 3; r++)
            EmojiGrid.RowDefinitions.Add(new RowDefinition { Height = GridLength.Auto });

        for (var i = 0; i < emojis.Length; i++)
        {
            var em = emojis[i];
            var btn = new Button
            {
                Style = (Style)Application.Current.Resources["MdGhostButtonStyle"],
                Content = em,
                FontSize = 18,
                Padding = new Thickness(7, 5, 7, 5),
                CornerRadius = new CornerRadius(8),
            };
            btn.Click += (_, _) =>
            {
                var cur = ViewModel.Draft ?? "";
                var caret = Math.Clamp(ComposerBox.SelectionStart, 0, cur.Length);
                ViewModel.Draft = cur.Insert(caret, em);
                EmojiFlyout.Hide();
                ComposerBox.Focus(FocusState.Programmatic);
                ComposerBox.SelectionStart = caret + em.Length;
            };
            Grid.SetColumn(btn, i % 8);
            Grid.SetRow(btn, i / 8);
            EmojiGrid.Children.Add(btn);
        }
    }

    private void OnPeerSwitcherClick(object sender, RoutedEventArgs e)
    {
        var peers = ViewModel.GetAvailablePeers();
        var flyout = new MenuFlyout { Placement = Microsoft.UI.Xaml.Controls.Primitives.FlyoutPlacementMode.BottomEdgeAlignedLeft };
        if (peers.Count == 0)
        {
            flyout.Items.Add(new MenuFlyoutItem { Text = I18n.T("newSession.emptyTitle"), IsEnabled = false });
        }
        else
        {
            var curKey = ShellViewModel.KeyFor(ViewModel.PeerId, ViewModel.PeerFingerprint);
            foreach (var p in peers)
            {
                var item = new ToggleMenuFlyoutItem
                {
                    Text = $"{p.Name}  ({p.StatusLabel})",
                    IsChecked = string.Equals(ShellViewModel.KeyFor(p.Id, p.Fingerprint), curKey, StringComparison.OrdinalIgnoreCase),
                };
                var chosen = p;
                item.Click += (_, _) =>
                {
                    ViewModel.SelectPeer(chosen.Id, chosen.Fingerprint);
                    PeerSwitched?.Invoke(this, (chosen.Id, chosen.Fingerprint));
                };
                flyout.Items.Add(item);
            }
        }
        flyout.ShowAt(PeerSwitcherBtn);
    }

    private void OnMessagesViewChanged(object? sender, ScrollViewerViewChangedEventArgs e)
    {
        if (sender is not ScrollViewer sv) return;
        if (!_scrollQueued && !_loadingOlder)
            _followLatest = sv.ScrollableHeight - sv.VerticalOffset < 48;

        // 向上滚动接近顶部时自动无感懒加载更早一页历史消息，并锚定当前视口位置
        if (!_loadingOlder && !_scrollQueued && sv.ScrollableHeight > 0 && sv.VerticalOffset < 56 && ViewModel.HasOlderMessages)
        {
            PrependOlderPreservingViewport(sv);
        }
    }

    private void OnLoadOlderClick(object sender, RoutedEventArgs e)
    {
        var sv = EnsureScrollerHooked();
        if (sv is not null)
            PrependOlderPreservingViewport(sv);
        else
            ViewModel.LoadOlderMessages();
    }

    private void PrependOlderPreservingViewport(ScrollViewer sv)
    {
        if (_loadingOlder || !ViewModel.HasOlderMessages) return;
        _loadingOlder = true;
        try
        {
            var distFromBottom = sv.ScrollableHeight - sv.VerticalOffset;
            var added = ViewModel.LoadOlderMessages();
            if (added > 0)
            {
                MessagesList.UpdateLayout();
                var targetOffset = Math.Max(0, sv.ScrollableHeight - distFromBottom);
                sv.ChangeView(null, targetOffset, null, disableAnimation: true);
            }
        }
        finally
        {
            _loadingOlder = false;
        }
    }

    private void QueueScrollToLatest()
    {
        if (!_followLatest || _scrollQueued) return;
        _scrollQueued = true;
        DispatcherQueue.TryEnqueue(Microsoft.UI.Dispatching.DispatcherQueuePriority.Low, () =>
        {
            try
            {
                if (ViewModel.Messages.Count > 0)
                {
                    MessagesList.ScrollIntoView(ViewModel.Messages[^1], ScrollIntoViewAlignment.Default);
                    var sv = EnsureScrollerHooked();
                    if (sv is not null)
                    {
                        MessagesList.UpdateLayout();
                        sv.ChangeView(null, sv.ScrollableHeight, null, disableAnimation: true);
                    }
                }
            }
            catch { }
            finally
            {
                _scrollQueued = false;
            }
        });
    }

    /// <summary>composer 里按 Enter 直接发送（Shift+Enter 保留）。</summary>
    private void OnComposerKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key != VirtualKey.Enter) return;
        var shift = (Microsoft.UI.Input.InputKeyboardSource
            .GetKeyStateForCurrentThread(VirtualKey.Shift)
            & Windows.UI.Core.CoreVirtualKeyStates.Down) == Windows.UI.Core.CoreVirtualKeyStates.Down;
        if (shift) return;
        e.Handled = true;
        if (ViewModel.SendTextCommand.CanExecute(null))
            ViewModel.SendTextCommand.Execute(null);
    }

    // ─── Ctrl+V 与一键粘贴发送 ───────────────────────────────────────────

    private async void OnRootPreviewKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key != VirtualKey.V || !ViewModel.HasPeer) return;
        var ctrl = (Microsoft.UI.Input.InputKeyboardSource
            .GetKeyStateForCurrentThread(VirtualKey.Control)
            & Windows.UI.Core.CoreVirtualKeyStates.Down) == Windows.UI.Core.CoreVirtualKeyStates.Down;
        if (!ctrl) return;

        DataPackageView dataView;
        try { dataView = Clipboard.GetContent(); }
        catch { return; }

        if (dataView.Contains(StandardDataFormats.StorageItems) || dataView.Contains(StandardDataFormats.Bitmap))
        {
            e.Handled = true;
            await PasteFromDataViewAsync(dataView, sendTextImmediately: false);
        }
        else if (ComposerBox.FocusState == FocusState.Unfocused && dataView.Contains(StandardDataFormats.Text))
        {
            e.Handled = true;
            await PasteFromDataViewAsync(dataView, sendTextImmediately: false);
        }
    }

    private async void OnPasteClick(object sender, RoutedEventArgs e)
    {
        if (!ViewModel.HasPeer) return;
        DataPackageView dataView;
        try { dataView = Clipboard.GetContent(); }
        catch { return; }
        await PasteFromDataViewAsync(dataView, sendTextImmediately: true);
    }

    private async Task PasteFromDataViewAsync(DataPackageView dataView, bool sendTextImmediately)
    {
        try
        {
            if (dataView.Contains(StandardDataFormats.StorageItems))
            {
                var items = await dataView.GetStorageItemsAsync();
                var sent = false;
                foreach (var item in items.OfType<StorageFile>())
                {
                    if (!string.IsNullOrEmpty(item.Path))
                    {
                        ViewModel.SendDroppedFile(item.Path);
                        sent = true;
                    }
                }
                if (sent) return;
            }

            if (dataView.Contains(StandardDataFormats.Bitmap))
            {
                var bmpRef = await dataView.GetBitmapAsync();
                using IRandomAccessStreamWithContentType inStream = await bmpRef.OpenReadAsync();
                var decoder = await BitmapDecoder.CreateAsync(inStream);
                using var softBmp = await decoder.GetSoftwareBitmapAsync(
                    BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied);

                var tempDir = Path.Combine(Path.GetTempPath(), "MeshDrop");
                Directory.CreateDirectory(tempDir);
                var folder = await StorageFolder.GetFolderFromPathAsync(tempDir);
                var outFile = await folder.CreateFileAsync(
                    $"Clipboard_{DateTime.Now:yyyyMMdd_HHmmss}.png",
                    CreationCollisionOption.GenerateUniqueName);
                using (IRandomAccessStream outStream = await outFile.OpenAsync(FileAccessMode.ReadWrite))
                {
                    var encoder = await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId, outStream);
                    encoder.SetSoftwareBitmap(softBmp);
                    await encoder.FlushAsync();
                }
                ViewModel.SendDroppedFile(outFile.Path);
                return;
            }

            if (dataView.Contains(StandardDataFormats.Text))
            {
                var text = await dataView.GetTextAsync();
                if (string.IsNullOrWhiteSpace(text)) return;
                if (sendTextImmediately)
                {
                    ViewModel.SendText(text);
                }
                else
                {
                    ViewModel.Draft = string.IsNullOrEmpty(ViewModel.Draft) ? text : ViewModel.Draft + text;
                    ComposerBox.Focus(FocusState.Programmatic);
                }
            }
        }
        catch { }
    }

    // ─── 拖文件发送 ──────────────────────────────────────────────────────

    private void OnDragOver(object sender, DragEventArgs e)
    {
        if (e.DataView.Contains(StandardDataFormats.StorageItems))
        {
            e.AcceptedOperation = DataPackageOperation.Copy;
            DropOverlay.Visibility = Visibility.Visible;
            if (e.DragUIOverride is { } o)
            {
                o.Caption = I18n.T("chat.dropToSendCaption");
                o.IsCaptionVisible = true;
                o.IsGlyphVisible = true;
            }
        }
        else
        {
            e.AcceptedOperation = DataPackageOperation.None;
        }
    }

    private void OnDragLeave(object sender, DragEventArgs e)
    {
        DropOverlay.Visibility = Visibility.Collapsed;
    }

    private async void OnDrop(object sender, DragEventArgs e)
    {
        DropOverlay.Visibility = Visibility.Collapsed;
        if (!e.DataView.Contains(StandardDataFormats.StorageItems)) return;

        var deferral = e.GetDeferral();
        try
        {
            var items = await e.DataView.GetStorageItemsAsync();
            foreach (var item in items.OfType<StorageFile>())
                ViewModel.SendDroppedFile(item.Path);
        }
        catch { }
        finally { deferral.Complete(); }
    }
}
