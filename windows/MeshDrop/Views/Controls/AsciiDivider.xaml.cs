using Microsoft.UI.Xaml;

namespace MeshDrop.Views.Controls;

public sealed partial class AsciiDivider : Microsoft.UI.Xaml.Controls.UserControl
{
    public static readonly DependencyProperty LabelProperty = DependencyProperty.Register(
        nameof(Label), typeof(string), typeof(AsciiDivider),
        new PropertyMetadata("", (d, _) => ((AsciiDivider)d).Sync()));

    public static readonly DependencyProperty CleanLabelProperty = DependencyProperty.Register(
        nameof(CleanLabel), typeof(string), typeof(AsciiDivider), new PropertyMetadata(""));

    public static readonly DependencyProperty HeaderVisibilityProperty = DependencyProperty.Register(
        nameof(HeaderVisibility), typeof(Visibility), typeof(AsciiDivider), new PropertyMetadata(Visibility.Collapsed));

    public string Label
    {
        get => (string)GetValue(LabelProperty);
        set => SetValue(LabelProperty, value);
    }

    public string CleanLabel
    {
        get => (string)GetValue(CleanLabelProperty);
        set => SetValue(CleanLabelProperty, value);
    }

    public Visibility HeaderVisibility
    {
        get => (Visibility)GetValue(HeaderVisibilityProperty);
        set => SetValue(HeaderVisibilityProperty, value);
    }

    public AsciiDivider()
    {
        InitializeComponent();
        Sync();
    }

    private void Sync()
    {
        var cleaned = (Label ?? "").Trim(' ', '─', '-', '+');
        CleanLabel = cleaned;
        HeaderVisibility = string.IsNullOrEmpty(cleaned) ? Visibility.Collapsed : Visibility.Visible;
    }
}
