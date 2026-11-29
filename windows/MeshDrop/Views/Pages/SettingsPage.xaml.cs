using System;
using MeshDrop.ViewModels;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Windows.System;

namespace MeshDrop.Views.Pages;

public sealed partial class SettingsPage : UserControl
{
    public SettingsViewModel ViewModel { get; }

    public SettingsPage()
    {
        ViewModel = new SettingsViewModel();
        InitializeComponent();
    }

    private void OnAddVpnPeerClick(object sender, RoutedEventArgs e) => ViewModel.AddVpnPeerFromInput();

    private void OnVpnPeerKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key != VirtualKey.Enter) return;
        e.Handled = true;
        ViewModel.AddVpnPeerFromInput();
    }

    private void OnRemoveVpnPeerClick(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: string addr })
            ViewModel.RemoveVpnPeer(addr);
    }

    private void OnRescanVpnClick(object sender, RoutedEventArgs e) => ViewModel.RescanVpnPeers();

    private async void OnOpenReceiveFolder(object sender, RoutedEventArgs e)
    {
        try
        {
            System.IO.Directory.CreateDirectory(ViewModel.ReceiveDir);
            await Launcher.LaunchFolderPathAsync(ViewModel.ReceiveDir);
        }
        catch (Exception ex)
        {
            var dialog = new ContentDialog
            {
                Title = I18n.T("settings.openFolderTitle"),
                Content = ex.Message,
                CloseButtonText = I18n.T("common.cancel.Text"),
                XamlRoot = XamlRoot,
            };
            await dialog.ShowAsync();
        }
    }

    private async void OnResetIdentityClick(object sender, RoutedEventArgs e)
    {
        await ViewModel.ResetIdentityCommand.ExecuteAsync(XamlRoot);
    }
}
