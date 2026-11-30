using System;
using MeshDrop.ViewModels;
using Microsoft.UI.Xaml;
using Windows.ApplicationModel.DataTransfer;
using Windows.System;

namespace MeshDrop.Views.Pages;

public sealed partial class ClipboardPage : Microsoft.UI.Xaml.Controls.UserControl
{
    public ClipboardViewModel ViewModel { get; }
    private bool _subscribed;
    private bool _dirty = true;

    public ClipboardPage()
    {
        ViewModel = new ClipboardViewModel();
        InitializeComponent();
        Loaded += OnLoaded;
        Unloaded += OnUnloaded;
        RegisterPropertyChangedCallback(VisibilityProperty, async (_, _) =>
        {
            if (Visibility == Visibility.Visible && _dirty)
            {
                _dirty = false;
                await ViewModel.RefreshHistoryAsync();
            }
        });
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (!_subscribed)
        {
            _subscribed = true;
            try
            {
                Clipboard.ContentChanged += OnSystemClipboardChanged;
                Clipboard.HistoryChanged += OnSystemClipboardHistoryChanged;
            }
            catch { }
        }
        if (Visibility == Visibility.Visible && _dirty)
        {
            _dirty = false;
            await ViewModel.RefreshHistoryAsync();
        }
    }

    private void OnUnloaded(object sender, RoutedEventArgs e)
    {
        if (!_subscribed) return;
        _subscribed = false;
        try
        {
            Clipboard.ContentChanged -= OnSystemClipboardChanged;
            Clipboard.HistoryChanged -= OnSystemClipboardHistoryChanged;
        }
        catch { }
    }

    private void OnSystemClipboardChanged(object? sender, object e)
    {
        if (Visibility != Visibility.Visible)
        {
            _dirty = true;
            return;
        }
        DispatcherQueue.TryEnqueue(async () => await ViewModel.RefreshHistoryAsync());
    }

    private void OnSystemClipboardHistoryChanged(object? sender, ClipboardHistoryChangedEventArgs e)
    {
        if (Visibility != Visibility.Visible)
        {
            _dirty = true;
            return;
        }
        DispatcherQueue.TryEnqueue(async () => await ViewModel.RefreshHistoryAsync());
    }

    private async void OnRefreshClick(object sender, RoutedEventArgs e)
    {
        _dirty = false;
        await ViewModel.RefreshHistoryAsync();
    }

    private async void OnSendSingleHistoryItemClick(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement fe && fe.Tag is LocalClipboardHistoryItem item)
            await ViewModel.SendItemAsync(item);
    }

    private async void OnOpenWindowsClipboardSettingsClick(object sender, RoutedEventArgs e)
    {
        try { await Launcher.LaunchUriAsync(new Uri("ms-settings:clipboard")); } catch { }
    }

    private void OnCopy_Click(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement fe && fe.Tag is string content)
        {
            var pkg = new DataPackage();
            pkg.SetText(content);
            Clipboard.SetContent(pkg);
        }
    }

    private void OnForwardInboxClick(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement fe && fe.Tag is string content)
            ViewModel.ForwardInboxContent(content);
    }
}
