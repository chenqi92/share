using System;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;
using MeshDrop.Mock;

namespace MeshDrop.Views.Controls;

public sealed partial class TransferRowControl : Microsoft.UI.Xaml.Controls.UserControl
{
    public event EventHandler? CancelRequested;

    public static new readonly DependencyProperty NameProperty = DependencyProperty.Register(
        nameof(Name), typeof(string), typeof(TransferRowControl), new PropertyMetadata(""));

    public static readonly DependencyProperty SizeProperty = DependencyProperty.Register(
        nameof(Size), typeof(string), typeof(TransferRowControl), new PropertyMetadata(""));

    public static readonly DependencyProperty ExtProperty = DependencyProperty.Register(
        nameof(Ext), typeof(string), typeof(TransferRowControl), new PropertyMetadata(""));

    public static readonly DependencyProperty FromToProperty = DependencyProperty.Register(
        nameof(FromTo), typeof(string), typeof(TransferRowControl), new PropertyMetadata(""));

    public static readonly DependencyProperty StateProperty = DependencyProperty.Register(
        nameof(State), typeof(MockTransferState), typeof(TransferRowControl),
        new PropertyMetadata(MockTransferState.Done, (d, _) => ((TransferRowControl)d).Apply()));

    public static readonly DependencyProperty ProgressProperty = DependencyProperty.Register(
        nameof(Progress), typeof(double), typeof(TransferRowControl),
        new PropertyMetadata(0.0, (d, _) => ((TransferRowControl)d).Apply()));

    public static readonly DependencyProperty SpeedProperty = DependencyProperty.Register(
        nameof(Speed), typeof(string), typeof(TransferRowControl),
        new PropertyMetadata(null, (d, _) => ((TransferRowControl)d).Apply()));

    public static readonly DependencyProperty EtaProperty = DependencyProperty.Register(
        nameof(Eta), typeof(string), typeof(TransferRowControl),
        new PropertyMetadata("", (d, _) => ((TransferRowControl)d).Apply()));

    public static readonly DependencyProperty StateBrushProperty = DependencyProperty.Register(
        nameof(StateBrush), typeof(Brush), typeof(TransferRowControl),
        new PropertyMetadata(new SolidColorBrush(Microsoft.UI.Colors.Gray)));

    public static readonly DependencyProperty StateTextProperty = DependencyProperty.Register(
        nameof(StateText), typeof(string), typeof(TransferRowControl), new PropertyMetadata(""));

    public static readonly DependencyProperty EtaTextProperty = DependencyProperty.Register(
        nameof(EtaText), typeof(string), typeof(TransferRowControl), new PropertyMetadata(""));

    public static readonly DependencyProperty ProgressVisibilityProperty = DependencyProperty.Register(
        nameof(ProgressVisibility), typeof(Visibility), typeof(TransferRowControl),
        new PropertyMetadata(Visibility.Collapsed));

    public static readonly DependencyProperty CancelVisibilityProperty = DependencyProperty.Register(
        nameof(CancelVisibility), typeof(Visibility), typeof(TransferRowControl),
        new PropertyMetadata(Visibility.Collapsed));

    public static readonly DependencyProperty FileActionsVisibilityProperty = DependencyProperty.Register(
        nameof(FileActionsVisibility), typeof(Visibility), typeof(TransferRowControl),
        new PropertyMetadata(Visibility.Collapsed));

    public static readonly DependencyProperty LocalPathProperty = DependencyProperty.Register(
        nameof(LocalPath), typeof(string), typeof(TransferRowControl),
        new PropertyMetadata(null, (d, _) => ((TransferRowControl)d).Apply()));

    public new string Name { get => (string)GetValue(NameProperty); set => SetValue(NameProperty, value); }
    public string Size { get => (string)GetValue(SizeProperty); set => SetValue(SizeProperty, value); }
    public string Ext { get => (string)GetValue(ExtProperty); set => SetValue(ExtProperty, value); }
    public string FromTo { get => (string)GetValue(FromToProperty); set => SetValue(FromToProperty, value); }
    public MockTransferState State { get => (MockTransferState)GetValue(StateProperty); set => SetValue(StateProperty, value); }
    public double Progress { get => (double)GetValue(ProgressProperty); set => SetValue(ProgressProperty, value); }
    public string? Speed { get => (string?)GetValue(SpeedProperty); set => SetValue(SpeedProperty, value); }
    public string Eta { get => (string)GetValue(EtaProperty); set => SetValue(EtaProperty, value); }
    public Brush StateBrush { get => (Brush)GetValue(StateBrushProperty); set => SetValue(StateBrushProperty, value); }
    public string StateText { get => (string)GetValue(StateTextProperty); set => SetValue(StateTextProperty, value); }
    public string EtaText { get => (string)GetValue(EtaTextProperty); set => SetValue(EtaTextProperty, value); }

    public Visibility ProgressVisibility
    {
        get => (Visibility)GetValue(ProgressVisibilityProperty);
        set => SetValue(ProgressVisibilityProperty, value);
    }
    public Visibility CancelVisibility
    {
        get => (Visibility)GetValue(CancelVisibilityProperty);
        set => SetValue(CancelVisibilityProperty, value);
    }
    public Visibility FileActionsVisibility
    {
        get => (Visibility)GetValue(FileActionsVisibilityProperty);
        set => SetValue(FileActionsVisibilityProperty, value);
    }
    public string? LocalPath { get => (string?)GetValue(LocalPathProperty); set => SetValue(LocalPathProperty, value); }

    private void OnCancelClick(object sender, RoutedEventArgs e) => CancelRequested?.Invoke(this, EventArgs.Empty);
    private void OnRowOpen(object sender, RoutedEventArgs e) => FileActions.Open(LocalPath);
    private void OnRowReveal(object sender, RoutedEventArgs e) => FileActions.Reveal(LocalPath);
    private void OnRowSaveCopy(object sender, RoutedEventArgs e) => FileActions.SaveCopy(LocalPath);

    public TransferRowControl()
    {
        InitializeComponent();
        Microsoft.UI.Xaml.Controls.ToolTipService.SetToolTip(CancelButton, I18n.T("transfers.cancel"));
        Loaded += (_, _) => Apply();
        ActualThemeChanged += (_, _) => Apply();
    }

    private void Apply()
    {
        switch (State)
        {
            case MockTransferState.Sending:
                StateBrush = ThemeRes.Brush(this, "MdFlameBrush");
                StateText = string.IsNullOrEmpty(Speed) ? I18n.T("transfers.stateSending") : I18n.T("transfers.stateSendingFormat", Speed);
                ProgressVisibility = Visibility.Visible;
                CancelVisibility = Visibility.Visible;
                break;
            case MockTransferState.Receiving:
                StateBrush = ThemeRes.Brush(this, "MdSkyBrush");
                StateText = string.IsNullOrEmpty(Speed) ? I18n.T("transfers.stateReceiving") : I18n.T("transfers.stateReceivingFormat", Speed);
                ProgressVisibility = Visibility.Visible;
                CancelVisibility = Visibility.Visible;
                break;
            case MockTransferState.Done:
                StateBrush = ThemeRes.Brush(this, "MdLimeDeepBrush");
                StateText = I18n.T("transfers.stateDone");
                ProgressVisibility = Visibility.Collapsed;
                CancelVisibility = Visibility.Collapsed;
                break;
            case MockTransferState.Failed:
                StateBrush = ThemeRes.Brush(this, "MdErrorBrush");
                StateText = I18n.T("transfers.stateFailed");
                ProgressVisibility = Visibility.Collapsed;
                CancelVisibility = Visibility.Collapsed;
                break;
            case MockTransferState.Queued:
            default:
                StateBrush = ThemeRes.Brush(this, "MdInk45Brush");
                StateText = I18n.T("transfers.stateQueued");
                ProgressVisibility = Visibility.Collapsed;
                CancelVisibility = Visibility.Collapsed;
                break;
        }

        FileActionsVisibility = (State == MockTransferState.Done && FileActions.Exists(LocalPath))
            ? Visibility.Visible : Visibility.Collapsed;
        EtaText = string.IsNullOrEmpty(Eta) ? "" : $"ETA {Eta}";
    }
}
