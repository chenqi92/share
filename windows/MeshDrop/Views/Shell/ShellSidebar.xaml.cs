using System;
using MeshDrop.ViewModels;
using MeshDrop.Views.Controls;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.UI;

namespace MeshDrop.Views.Shell;

public sealed partial class ShellSidebar : UserControl
{
    public ShellViewModel ViewModel { get; }

    public event EventHandler<ShellSection>? SectionChanged;
    public event EventHandler<string>? PeerChosen;
    public event EventHandler<SidebarPeerItem>? PeerItemChosen;

    private ShellSection _currentSection = ShellSection.Discovery;

    public ShellSidebar()
    {
        ViewModel = new ShellViewModel();
        InitializeComponent();
        SetupTooltips();
        SetActiveSection(ViewModel.Section);
        Loaded += (_, _) => SetActiveSection(_currentSection);
        ActualThemeChanged += (_, _) => SetActiveSection(_currentSection);
    }

    public ShellSidebar(ShellViewModel vm)
    {
        ViewModel = vm;
        InitializeComponent();
        SetupTooltips();
        SetActiveSection(ViewModel.Section);
        Loaded += (_, _) => SetActiveSection(_currentSection);
        ActualThemeChanged += (_, _) => SetActiveSection(_currentSection);
    }

    private void SetupTooltips()
    {
        ToolTipService.SetToolTip(ToolClipboardBtn, I18n.T("shell.nav.clipboard"));
        ToolTipService.SetToolTip(ToolTransfersBtn, I18n.T("shell.nav.transfers"));
        ToolTipService.SetToolTip(ToolHistoryBtn, I18n.T("shell.nav.history"));
        ToolTipService.SetToolTip(ToolTrustBtn, I18n.T("shell.nav.trust"));
        ToolTipService.SetToolTip(ToolSettingsBtn, I18n.T("shell.nav.settings"));
    }

    private void OnDiscovery_Click(object sender, RoutedEventArgs e)
    {
        ViewModel.ListMode = SidebarListMode.Nearby;
        Navigate(ShellSection.Discovery);
    }

    private void OnChat_Click(object sender, RoutedEventArgs e)
    {
        ViewModel.ListMode = SidebarListMode.Conversations;
        Navigate(ShellSection.Chat);
    }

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
        if (sender is FrameworkElement fe && fe.Tag is SidebarPeerItem item)
        {
            ViewModel.SetSelectedPeer(item.Id, item.Fingerprint);
            ViewModel.ListMode = SidebarListMode.Conversations;
            SetActiveSection(ShellSection.Chat);
            PeerItemChosen?.Invoke(this, item);
            PeerChosen?.Invoke(this, item.Id);
        }
    }

    public void SetSelectedPeer(string peerId, string? fingerprint = null)
    {
        ViewModel.SetSelectedPeer(peerId, fingerprint);
    }

    public void SetActiveSection(ShellSection section)
    {
        _currentSection = section;
        ViewModel.Section = section;
        if (section == ShellSection.Discovery)
            ViewModel.ListMode = SidebarListMode.Nearby;
        else if (section == ShellSection.Chat)
            ViewModel.ListMode = SidebarListMode.Conversations;

        ApplySegment(ModeNearbyBtn, ModeNearbyIcon, ModeNearbyLabel, ModeNearbyBadge, ModeNearbyBadgeText, section == ShellSection.Discovery);
        ApplySegment(ModeChatBtn, ModeChatIcon, ModeChatLabel, ModeChatBadge, ModeChatBadgeText, section == ShellSection.Chat);

        ApplyTool(ToolClipboardBtn, ToolClipboardIcon, section == ShellSection.Clipboard);
        ApplyTool(ToolTransfersBtn, ToolTransfersIcon, section == ShellSection.Transfers);
        ApplyTool(ToolHistoryBtn, ToolHistoryIcon, section == ShellSection.History);
        ApplyTool(ToolTrustBtn, ToolTrustIcon, section == ShellSection.Trust);
        ApplyTool(ToolSettingsBtn, ToolSettingsIcon, section == ShellSection.Settings);
    }

    private void ApplySegment(Button btn, FontIcon icon, TextBlock label, Border badge, TextBlock badgeText, bool active)
    {
        if (active)
        {
            btn.Background = ThemeRes.Brush(this, "MdPrimaryBgBrush");
            var white = new SolidColorBrush(Colors.White);
            icon.Foreground = white;
            label.Foreground = white;
            badge.Background = new SolidColorBrush(Color.FromArgb(0x3D, 0xFF, 0xFF, 0xFF));
            badgeText.Foreground = white;
        }
        else
        {
            btn.Background = new SolidColorBrush(Colors.Transparent);
            var muted = ThemeRes.Brush(this, "MdInk60Brush");
            icon.Foreground = muted;
            label.Foreground = muted;
            badge.Background = ThemeRes.Brush(this, "MdLimeFillBrush");
            badgeText.Foreground = ThemeRes.Brush(this, "MdLimeBrush");
        }
    }

    private void ApplyTool(Button btn, FontIcon icon, bool active)
    {
        if (active)
        {
            btn.Background = ThemeRes.Brush(this, "MdPrimaryBgBrush");
            btn.BorderBrush = new SolidColorBrush(Colors.Transparent);
            icon.Foreground = new SolidColorBrush(Colors.White);
        }
        else
        {
            btn.Background = ThemeRes.Brush(this, "MdCardBrush");
            btn.BorderBrush = ThemeRes.Brush(this, "MdCardRimBrush");
            icon.Foreground = ThemeRes.Brush(this, "MdInk80Brush");
        }
    }
}
