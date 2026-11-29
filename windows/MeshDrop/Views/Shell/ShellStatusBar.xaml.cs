using Microsoft.UI.Xaml;
using MeshDrop.Transport;
using MeshDrop.Views.Controls;

namespace MeshDrop.Views.Shell;

public sealed partial class ShellStatusBar : Microsoft.UI.Xaml.Controls.UserControl
{
    private readonly ShareEngine _engine = ShareEngine.Shared;

    public ShellStatusBar()
    {
        InitializeComponent();
        Loaded += (_, _) => { Refresh(); Subscribe(); };
        ActualThemeChanged += (_, _) => Refresh();
        Unloaded += (_, _) => Unsubscribe();
    }

    private void Subscribe()
    {
        _engine.PropertyChanged += OnEngineChanged;
        _engine.Devices.CollectionChanged += OnDevicesChanged;
    }

    private void Unsubscribe()
    {
        _engine.PropertyChanged -= OnEngineChanged;
        _engine.Devices.CollectionChanged -= OnDevicesChanged;
    }

    private void OnEngineChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e)
    {
        DispatcherQueue.TryEnqueue(Refresh);
    }

    private void OnDevicesChanged(object? sender, System.Collections.Specialized.NotifyCollectionChangedEventArgs e)
    {
        DispatcherQueue.TryEnqueue(Refresh);
    }

    private void Refresh()
    {
        IpLabel.Text = _engine.LocalIp;
        PeerCountLabel.Text = I18n.T("status.peersFormat", _engine.Devices.Count);
        DisplayNameLabel.Text = _engine.DisplayName;

        if (_engine.IsStarting)
        {
            StateLabel.Text = I18n.T("status.scanning");
            var brush = ThemeRes.Brush(this, "MdFlameBrush");
            StateLabel.Foreground = brush;
            StatusDot.Fill = brush;
        }
        else if (_engine.IsRunning)
        {
            StateLabel.Text = I18n.T("status.online");
            var brush = ThemeRes.Brush(this, "MdLimeDeepBrush");
            StateLabel.Foreground = brush;
            StatusDot.Fill = brush;
        }
        else
        {
            StateLabel.Text = I18n.T("status.offline");
            var brush = ThemeRes.Brush(this, "MdErrorBrush");
            StateLabel.Foreground = brush;
            StatusDot.Fill = brush;
        }

        if (_engine.LastError is { } err && !string.IsNullOrEmpty(err))
        {
            ErrorLabel.Text = err;
            ErrorLabel.Visibility = Visibility.Visible;
        }
        else
        {
            ErrorLabel.Visibility = Visibility.Collapsed;
        }
    }
}
