using System;
using System.Collections.Specialized;
using System.IO;
using System.Linq;
using MeshDrop.Models;
using MeshDrop.Transport;
using MeshDrop.TrayIcon;
using MeshDrop.ViewModels;
using MeshDrop.Views.Controls;
using MeshDrop.Views.Shell;
using Microsoft.UI;
using Microsoft.UI.Composition.SystemBackdrops;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.System;
using WinRT.Interop;

namespace MeshDrop;

public sealed partial class MainWindow : Window
{
    private readonly TrayIconHost _tray = new();
    internal bool IsWindowActive { get; private set; }

    public MainWindow()
    {
        InitializeComponent();
        Title = "MeshDrop";
        TryApplyGlacierBackdrop();
        ConfigureFluentTitleBar();
        SetInitialSize();

        Sidebar.SectionChanged += OnSectionChanged;
        Sidebar.PeerChosen += OnPeerChosen;
        DiscoveryPg.StartSessionRequested += OnPeerChosen;
        _tray.OpenMainRequested += (_, _) => Activate();
        _tray.OpenSettingsRequested += (_, _) =>
        {
            Activate();
            Sidebar.SetActiveSection(ShellSection.Settings);
            ShowSection(ShellSection.Settings);
        };
        Activated += OnActivated;
        Closed += OnClosed;
        RootGrid.ActualThemeChanged += (_, _) => UpdateCaptionButtonColors();

        ShareEngine.Shared.PendingPairings.CollectionChanged += OnPendingChanged;
        ShareEngine.Shared.PendingFileOffers.CollectionChanged += OnPendingChanged;
        ShareEngine.Shared.Devices.CollectionChanged += (_, _) => RefreshTitleNetworkBadge();
        ShareEngine.Shared.VpnPeers.CollectionChanged += (_, _) => RefreshTitleNetworkBadge();
        ShareEngine.Shared.PropertyChanged += (_, _) => RefreshTitleNetworkBadge();

        AllowOnceButton.Content = I18n.T("toast.allowOnce");
        RejectButton.Content = I18n.T("toast.reject");
        RefreshIncoming();
        RefreshTitleNetworkBadge();
    }

    private void TryApplyGlacierBackdrop()
    {
        try
        {
            if (MicaController.IsSupported())
                SystemBackdrop = new MicaBackdrop();
            else if (DesktopAcrylicController.IsSupported())
                SystemBackdrop = new DesktopAcrylicBackdrop();
        }
        catch { }
    }

    private void ConfigureFluentTitleBar()
    {
        try
        {
            ExtendsContentIntoTitleBar = true;
            SetTitleBar(AppTitleBar);

            var hwnd = WindowNative.GetWindowHandle(this);
            var id = Win32Interop.GetWindowIdFromWindow(hwnd);
            var aw = AppWindow.GetFromWindowId(id);
            aw?.SetIcon(Path.Combine(AppContext.BaseDirectory, "Assets", "AppIcon.ico"));
            if (aw?.TitleBar is { } tb && AppWindowTitleBar.IsCustomizationSupported())
            {
                tb.ExtendsContentIntoTitleBar = true;
                tb.ButtonBackgroundColor = Colors.Transparent;
                tb.ButtonInactiveBackgroundColor = Colors.Transparent;
                if (tb.RightInset > 0)
                    RightInsetColumn.Width = new GridLength(Math.Max(138, tb.RightInset));
            }
            UpdateCaptionButtonColors();
        }
        catch { }
    }

    private void UpdateCaptionButtonColors()
    {
        try
        {
            var hwnd = WindowNative.GetWindowHandle(this);
            var id = Win32Interop.GetWindowIdFromWindow(hwnd);
            var aw = AppWindow.GetFromWindowId(id);
            if (aw?.TitleBar is not { } tb || !AppWindowTitleBar.IsCustomizationSupported()) return;
            var dark = ThemeRes.IsDark(RootGrid);
            tb.ButtonForegroundColor = dark
                ? Windows.UI.Color.FromArgb(0xFF, 0xF0, 0xF6, 0xFC)
                : Windows.UI.Color.FromArgb(0xFF, 0x0B, 0x19, 0x2C);
            tb.ButtonHoverBackgroundColor = dark
                ? Windows.UI.Color.FromArgb(0x22, 0xFF, 0xFF, 0xFF)
                : Windows.UI.Color.FromArgb(0x18, 0x0B, 0x19, 0x2C);
            tb.ButtonHoverForegroundColor = tb.ButtonForegroundColor;
        }
        catch { }
    }

    private void RefreshTitleNetworkBadge()
    {
        var engine = ShareEngine.Shared;
        var vpnIps = engine.VpnAddresses;
        var hasVpn = vpnIps.Count > 0 || engine.Devices.Any(d => d.ViaVpn);
        var ip = engine.LocalIp;
        TitleNetworkPillText.Text = hasVpn
            ? $"VPN + LAN · {engine.Devices.Count}"
            : $"LAN · {(string.IsNullOrEmpty(ip) ? "—" : ip)}";
        TitleLocalVpnText.Text = vpnIps.Count > 0
            ? $"VPN IP: {string.Join(", ", vpnIps)}"
            : I18n.T("settings.vpnNone");
    }

    private void OnTitleVpnAddClick(object sender, RoutedEventArgs e) => SubmitTitleVpnPeer();

    private void OnTitleVpnKeyDown(object sender, KeyRoutedEventArgs e)
    {
        if (e.Key != VirtualKey.Enter) return;
        e.Handled = true;
        SubmitTitleVpnPeer();
    }

    private void SubmitTitleVpnPeer()
    {
        var raw = TitleVpnPeerBox.Text?.Trim() ?? "";
        if (raw.Length == 0) return;
        ShareEngine.Shared.AddVpnPeer(raw);
        TitleVpnPeerBox.Text = "";
        RefreshTitleNetworkBadge();
    }

    private void OnTitleVpnRescanClick(object sender, RoutedEventArgs e)
    {
        ShareEngine.Shared.RefreshVpnDiscovery();
        RefreshTitleNetworkBadge();
    }

    private void OnTitleVpnSettingsClick(object sender, RoutedEventArgs e)
    {
        TitleVpnFlyout.Hide();
        Sidebar.SetActiveSection(ShellSection.Settings);
        ShowSection(ShellSection.Settings);
    }

    private bool _trayReady;

    private void OnActivated(object? sender, WindowActivatedEventArgs args)
    {
        IsWindowActive = args.WindowActivationState != WindowActivationState.Deactivated;

        if (_trayReady) return;
        _trayReady = true;
        try
        {
            _tray.Initialize();
            _tray.Attach(ShareEngine.Shared);
        }
        catch { }
    }

    private void OnClosed(object sender, WindowEventArgs args)
    {
        ShareEngine.Shared.PendingPairings.CollectionChanged -= OnPendingChanged;
        ShareEngine.Shared.PendingFileOffers.CollectionChanged -= OnPendingChanged;
        _tray.Dispose();
    }

    private void OnPendingChanged(object? sender, NotifyCollectionChangedEventArgs e) => RefreshIncoming();

    private void RefreshIncoming()
    {
        var engine = ShareEngine.Shared;
        var pairing = engine.PendingPairings.FirstOrDefault();
        var offer = engine.PendingFileOffers.FirstOrDefault();
        IncomingBar.Tag = (object?)pairing ?? offer;
        IncomingBar.IsOpen = IncomingBar.Tag is not null;
        AllowOnceButton.Visibility = pairing is null ? Visibility.Collapsed : Visibility.Visible;
        if (pairing is not null)
        {
            IncomingBar.Title = I18n.T("toast.pairingTitleFormat", pairing.Peer.Name);
            IncomingBar.Message = I18n.T("toast.fingerprintFormat", pairing.Peer.HumanFingerprint);
            AcceptButton.Content = I18n.T("toast.allowRemember");
        }
        else if (offer is not null)
        {
            IncomingBar.Title = I18n.T("toast.incomingFileTitleFormat", offer.Peer.Name);
            IncomingBar.Message = $"{offer.FileName} · {offer.FormattedSize}";
            AcceptButton.Content = I18n.T("toast.accept");
        }
    }

    private void OnIncomingDecision(object sender, RoutedEventArgs e)
    {
        if (IncomingBar.Tag is PendingPairing pairing)
        {
            var decision = ReferenceEquals(sender, AcceptButton) ? PairingDecision.Trust
                : ReferenceEquals(sender, AllowOnceButton) ? PairingDecision.AllowOnce : PairingDecision.Reject;
            ShareEngine.Shared.RespondToPairing(pairing.Id, decision);
        }
        else if (IncomingBar.Tag is PendingFileOffer offer)
            ShareEngine.Shared.RespondToFileOffer(offer.Id, ReferenceEquals(sender, AcceptButton));
    }

    private void OnSectionChanged(object? sender, ShellSection section) => ShowSection(section);

    private void OnPeerChosen(object? sender, string peerId)
    {
        if (!string.IsNullOrEmpty(peerId))
            ChatPg.ViewModel.PeerId = peerId;
        Sidebar.SetActiveSection(ShellSection.Chat);
        ShowSection(ShellSection.Chat);
    }

    private void ShowSection(ShellSection section)
    {
        DiscoveryPg.Visibility = Visibility.Collapsed;
        ChatPg.Visibility = Visibility.Collapsed;
        TransfersPg.Visibility = Visibility.Collapsed;
        HistoryPg.Visibility = Visibility.Collapsed;
        ClipboardPg.Visibility = Visibility.Collapsed;
        TrustPg.Visibility = Visibility.Collapsed;
        SettingsPg.Visibility = Visibility.Collapsed;

        switch (section)
        {
            case ShellSection.Discovery: DiscoveryPg.Visibility = Visibility.Visible; break;
            case ShellSection.Chat:      ChatPg.Visibility = Visibility.Visible;      break;
            case ShellSection.Transfers: TransfersPg.Visibility = Visibility.Visible; break;
            case ShellSection.History:   HistoryPg.Visibility = Visibility.Visible;   break;
            case ShellSection.Clipboard: ClipboardPg.Visibility = Visibility.Visible; break;
            case ShellSection.Trust:     TrustPg.Visibility = Visibility.Visible;     break;
            case ShellSection.Settings:  SettingsPg.Visibility = Visibility.Visible;  break;
        }
    }

    private void SetInitialSize()
    {
        try
        {
            var hwnd = WindowNative.GetWindowHandle(this);
            var id = Win32Interop.GetWindowIdFromWindow(hwnd);
            var aw = AppWindow.GetFromWindowId(id);
            if (aw is null) return;
            var da = DisplayArea.GetFromWindowId(id, DisplayAreaFallback.Primary);
            if (da is not null)
            {
                var wa = da.WorkArea;
                int w = (int)(wa.Width * 0.82);
                int h = (int)(wa.Height * 0.86);
                aw.MoveAndResize(new Windows.Graphics.RectInt32(
                    wa.X + (wa.Width - w) / 2, wa.Y + (wa.Height - h) / 2, w, h));
            }
            else
            {
                aw.Resize(new Windows.Graphics.SizeInt32(1600, 1000));
            }
        }
        catch { }
    }
}
