using System;
using System.Collections.ObjectModel;
using System.Collections.Specialized;
using System.Threading.Tasks;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using MeshDrop.Mock;
using MeshDrop.Transport;
using MeshDrop.ViewModels;
using Windows.ApplicationModel.DataTransfer;

namespace MeshDrop.TrayIcon;

public sealed partial class TrayFlyout : Microsoft.UI.Xaml.Controls.UserControl
{
    public ObservableCollection<MockDevice> Devices { get; }

    public event EventHandler? OpenMainRequested;
    public event EventHandler? OpenSettingsRequested;

    public TrayFlyout()
    {
        Devices = new ProjectedCollection<MeshDrop.Models.Device, MockDevice>(
            ShareEngine.Shared.Devices, d => d.ToMock());
        InitializeComponent();
        Devices.CollectionChanged += OnDevicesChanged;
        UpdateOnlineCount();
    }

    private void SendButton_Loaded(object sender, RoutedEventArgs e)
    {
        if (sender is Button b)
            ToolTipService.SetToolTip(b, I18n.T("tray.sendClipboardTip"));
    }

    private void OpenMain_Click(object sender, RoutedEventArgs e) => OpenMainRequested?.Invoke(this, EventArgs.Empty);
    private void OpenSettings_Click(object sender, RoutedEventArgs e) => OpenSettingsRequested?.Invoke(this, EventArgs.Empty);

    private void OnDevicesChanged(object? sender, NotifyCollectionChangedEventArgs e) => UpdateOnlineCount();

    private void UpdateOnlineCount()
    {
        OnlineCount.Text = I18n.T("tray.onlineCountFormat", Devices.Count);
    }

    private async void SendClipboard_Click(object sender, RoutedEventArgs e)
    {
        if (sender is not Button btn || btn.Tag is not string deviceId) return;

        Models.Device? target = null;
        foreach (var d in ShareEngine.Shared.Devices)
        {
            if (d.Id == deviceId) { target = d; break; }
        }
        if (target is null) return;

        string? text = await ReadClipboardTextAsync();
        if (string.IsNullOrEmpty(text)) return;

        try { ShareEngine.Shared.SendText(target, text); }
        catch (Exception ex) { System.Diagnostics.Debug.WriteLine($"send fail: {ex}"); }
    }

    private static async Task<string?> ReadClipboardTextAsync()
    {
        try
        {
            var view = Clipboard.GetContent();
            if (view.Contains(StandardDataFormats.Text))
                return await view.GetTextAsync();
            if (view.Contains(StandardDataFormats.WebLink))
            {
                var uri = await view.GetWebLinkAsync();
                return uri?.ToString();
            }
            if (view.Contains(StandardDataFormats.Uri))
            {
                var uri = await view.GetUriAsync();
                return uri?.ToString();
            }
        }
        catch { }
        return null;
    }
}
