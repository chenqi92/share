using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;
using MeshDrop.Mock;

namespace MeshDrop.Views.Controls;

public sealed partial class ChipControl : Microsoft.UI.Xaml.Controls.UserControl
{
    public static readonly DependencyProperty TextProperty = DependencyProperty.Register(
        nameof(Text), typeof(string), typeof(ChipControl), new PropertyMetadata(""));

    public static readonly DependencyProperty ToneProperty = DependencyProperty.Register(
        nameof(Tone), typeof(ChipToneName), typeof(ChipControl),
        new PropertyMetadata(ChipToneName.Mute, (d, _) => ((ChipControl)d).Apply()));

    public static readonly DependencyProperty MonoProperty = DependencyProperty.Register(
        nameof(Mono), typeof(bool), typeof(ChipControl),
        new PropertyMetadata(false, (d, _) => ((ChipControl)d).Apply()));

    public string Text { get => (string)GetValue(TextProperty); set => SetValue(TextProperty, value); }
    public ChipToneName Tone { get => (ChipToneName)GetValue(ToneProperty); set => SetValue(ToneProperty, value); }
    public bool Mono { get => (bool)GetValue(MonoProperty); set => SetValue(MonoProperty, value); }

    public ChipControl()
    {
        InitializeComponent();
        Loaded += (_, _) => Apply();
        ActualThemeChanged += (_, _) => Apply();
    }

    private void Apply()
    {
        if (Label is null || Pill is null) return;

        switch (Tone)
        {
            case ChipToneName.Mute:
                Pill.Background = ThemeRes.Brush(this, "MdInk06Brush");
                Label.Foreground = ThemeRes.Brush(this, "MdInk60Brush");
                Pill.BorderBrush = new SolidColorBrush(Colors.Transparent);
                break;
            case ChipToneName.Lime:
                Pill.Background = ThemeRes.Brush(this, "MdEmeraldFillBrush");
                Label.Foreground = ThemeRes.Brush(this, "MdEmeraldTextBrush");
                Pill.BorderBrush = ThemeRes.Brush(this, "MdEmeraldRimBrush");
                break;
            case ChipToneName.Ink:
                Pill.Background = ThemeRes.Brush(this, "MdPrimaryBgBrush");
                Label.Foreground = ThemeRes.Brush(this, "MdPrimaryFgBrush");
                Pill.BorderBrush = new SolidColorBrush(Colors.Transparent);
                break;
            case ChipToneName.Outline:
                Pill.Background = ThemeRes.Brush(this, "MdCardBrush");
                Pill.BorderBrush = ThemeRes.Brush(this, "MdCardRimBrush");
                Label.Foreground = ThemeRes.Brush(this, "MdInk80Brush");
                break;
            case ChipToneName.Flame:
                Pill.Background = ThemeRes.Brush(this, "MdAquaFillBrush");
                Label.Foreground = ThemeRes.Brush(this, "MdAquaTextBrush");
                Pill.BorderBrush = ThemeRes.Brush(this, "MdAquaRimBrush");
                break;
            case ChipToneName.Sky:
                Pill.Background = ThemeRes.Brush(this, "MdIndigoFillBrush");
                Label.Foreground = ThemeRes.Brush(this, "MdIndigoTextBrush");
                Pill.BorderBrush = ThemeRes.Brush(this, "MdIndigoRimBrush");
                break;
            case ChipToneName.Error:
                Pill.Background = ThemeRes.Brush(this, "MdErrorFillBrush");
                Label.Foreground = ThemeRes.Brush(this, "MdErrorBrush");
                Pill.BorderBrush = ThemeRes.Brush(this, "MdErrorRimBrush");
                break;
        }

        Label.FontFamily = Mono
            ? (FontFamily)Application.Current.Resources["MdMonoFontFamily"]
            : (FontFamily)Application.Current.Resources["MdBodyFontFamily"];

        Label.CharacterSpacing = Mono ? 30 : 0;
    }
}
