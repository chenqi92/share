using System;
using MeshDrop.ViewModels;
using MeshDrop.Views.Controls;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;

namespace MeshDrop.Views.Shell;

public sealed partial class ShellSidebar : UserControl
{
    public ShellViewModel ViewModel { get; }

    public event EventHandler<ShellSection>? SectionChanged;
    public event EventHandler<string>? PeerChosen;

    private ShellSection _currentSection = ShellSection.Discovery;

    public ShellSidebar()
    {
        ViewModel = new ShellViewModel();
        InitializeComponent();
        ApplyStrings();
        SetActiveSection(ViewModel.Section);
        ActualThemeChanged += (_, _) => SetActiveSection(_currentSection);
    }

    public ShellSidebar(ShellViewModel vm)
    {
        ViewModel = vm;
        InitializeComponent();
        ApplyStrings();
        SetActiveSection(ViewModel.Section);
        ActualThemeChanged += (_, _) => SetActiveSection(_currentSection);
    }

    private void ApplyStrings()
    {
        PairedDivider.Label = I18n.T("shell.pairedDivider");
    }

    private void OnDiscovery_Click(object sender, RoutedEventArgs e) => Navigate(ShellSection.Discovery);
    private void OnChat_Click(object sender, RoutedEventArgs e) => Navigate(ShellSection.Chat);
    private void OnTransfers_Click(object sender, RoutedEventArgs e) => Navigate(ShellSection.Transfers);
    private void OnHistory_Click(object sender, RoutedEventArgs e) => Navigate(ShellSection.History);
    private void OnClipboard_Click(object sender, RoutedEventArgs e) => Navigate(ShellSection.Clipboard);
    private void OnTrust_Click(object sender, RoutedEventArgs e) => Navigate(ShellSection.Trust);
    private void OnSettings_Click(object sender, RoutedEventArgs e) => Navigate(ShellSection.Settings);

    private void Navigate(ShellSection section)
    {
        SetActiveSection(section);
        SectionChanged?.Invoke(this, section);
    }

    private void OnPeer_Click(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement fe && fe.Tag is string id)
        {
            SetActiveSection(ShellSection.Chat);
            PeerChosen?.Invoke(this, id);
        }
    }

    public void SetActiveSection(ShellSection section)
    {
        _currentSection = section;
        ApplyNav(NavDiscovery, NavDiscoveryLabel, NavDiscoveryBar, section == ShellSection.Discovery);
        ApplyNav(NavChat, NavChatLabel, NavChatBar, section == ShellSection.Chat);
        ApplyNav(NavTransfers, NavTransfersLabel, NavTransfersBar, section == ShellSection.Transfers);
        ApplyNav(NavHistory, NavHistoryLabel, NavHistoryBar, section == ShellSection.History);
        ApplyNav(NavClipboard, NavClipboardLabel, NavClipboardBar, section == ShellSection.Clipboard);
        ApplyNav(NavTrust, NavTrustLabel, NavTrustBar, section == ShellSection.Trust);
        ApplyNav(NavSettings, NavSettingsLabel, NavSettingsBar, section == ShellSection.Settings);
    }

    private void ApplyNav(Button button, TextBlock label, Border indicator, bool active)
    {
        indicator.Visibility = active ? Visibility.Visible : Visibility.Collapsed;
        if (active)
        {
            button.Background = ThemeRes.Brush(this, "MdInk06Brush");
            button.BorderBrush = ThemeRes.Brush(this, "MdCardRimBrush");
            button.BorderThickness = new Thickness(1);
            label.Foreground = ThemeRes.Brush(this, "MdInkBrush");
            label.FontWeight = Microsoft.UI.Text.FontWeights.SemiBold;
        }
        else
        {
            button.Background = new SolidColorBrush(Microsoft.UI.Colors.Transparent);
            button.BorderThickness = new Thickness(0);
            label.Foreground = ThemeRes.Brush(this, "MdInk80Brush");
            label.FontWeight = Microsoft.UI.Text.FontWeights.Normal;
        }
    }
}
