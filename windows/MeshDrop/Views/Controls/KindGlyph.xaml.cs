using Microsoft.UI.Xaml;
using MeshDrop.Mock;

namespace MeshDrop.Views.Controls;

public sealed partial class KindGlyph : Microsoft.UI.Xaml.Controls.UserControl
{
    public static readonly DependencyProperty SizeProperty = DependencyProperty.Register(
        nameof(Size), typeof(double), typeof(KindGlyph), new PropertyMetadata(11.0));

    public static readonly DependencyProperty KindProperty = DependencyProperty.Register(
        nameof(Kind), typeof(MockKind), typeof(KindGlyph),
        new PropertyMetadata(MockKind.Mac, (d, _) => ((KindGlyph)d).Apply()));

    public double Size { get => (double)GetValue(SizeProperty); set => SetValue(SizeProperty, value); }
    public MockKind Kind { get => (MockKind)GetValue(KindProperty); set => SetValue(KindProperty, value); }

    public KindGlyph()
    {
        InitializeComponent();
        Loaded += (_, _) => Apply();
    }

    private void Apply()
    {
        if (GlyphIcon is null) return;
        GlyphIcon.Glyph = Kind switch
        {
            MockKind.Mac => "\uE7F8",     // Laptop / Mac
            MockKind.Win => "\uE770",     // Desktop PC
            MockKind.Ipad => "\uE70A",    // Tablet
            MockKind.Ios => "\uE8EA",     // Phone
            MockKind.Android => "\uE8EA", // Phone
            MockKind.Linux => "\uE756",   // Terminal
            _ => "\uE7F8",
        };
    }
}
