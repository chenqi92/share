using System;
using System.Collections.Generic;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Animation;
using Microsoft.UI.Xaml.Shapes;
using MeshDrop.Mock;
using Windows.UI;

namespace MeshDrop.Views.Controls;

public sealed partial class Radar : Microsoft.UI.Xaml.Controls.UserControl
{
    public static readonly DependencyProperty DiameterProperty = DependencyProperty.Register(
        nameof(Diameter), typeof(double), typeof(Radar),
        new PropertyMetadata(400.0, (d, _) => ((Radar)d).Rebuild()));

    public static readonly DependencyProperty DevicesProperty = DependencyProperty.Register(
        nameof(Devices), typeof(IReadOnlyList<MockDevice>), typeof(Radar),
        new PropertyMetadata(null, (d, _) => ((Radar)d).Rebuild()));

    public static readonly DependencyProperty SelectedIdProperty = DependencyProperty.Register(
        nameof(SelectedId), typeof(string), typeof(Radar),
        new PropertyMetadata(null, (d, _) => ((Radar)d).Rebuild()));

    public static readonly DependencyProperty VariantProperty = DependencyProperty.Register(
        nameof(Variant), typeof(string), typeof(Radar),
        new PropertyMetadata("sweep", (d, _) => ((Radar)d).Rebuild()));

    public double Diameter { get => (double)GetValue(DiameterProperty); set => SetValue(DiameterProperty, value); }
    public IReadOnlyList<MockDevice>? Devices { get => (IReadOnlyList<MockDevice>?)GetValue(DevicesProperty); set => SetValue(DevicesProperty, value); }
    public string? SelectedId { get => (string?)GetValue(SelectedIdProperty); set => SetValue(SelectedIdProperty, value); }
    public string Variant { get => (string)GetValue(VariantProperty); set => SetValue(VariantProperty, value); }

    public event EventHandler<string>? DeviceSelected;

    private Storyboard? _sweepStory;

    public Radar()
    {
        InitializeComponent();
        var engine = MeshDrop.Transport.ShareEngine.Shared;
        Loaded += (_, _) =>
        {
            CenterIp.Text = engine.LocalIp;
            engine.PropertyChanged += OnEnginePropertyChanged;
            Rebuild();
            StartSweep();
        };
        ActualThemeChanged += (_, _) => Rebuild();
        Unloaded += (_, _) =>
        {
            engine.PropertyChanged -= OnEnginePropertyChanged;
            _sweepStory?.Stop();
        };
    }

    private void OnEnginePropertyChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(MeshDrop.Transport.ShareEngine.LocalIp))
            CenterIp.Text = MeshDrop.Transport.ShareEngine.Shared.LocalIp;
    }

    internal void Rebuild()
    {
        if (GridLayer is null) return;

        var dark = ThemeRes.IsDark(this);
        var d = Diameter;
        Root.Width = d;
        Root.Height = d;
        var r = d / 2;

        Ring1.Width = Ring1.Height = d * 1.0 - 8;
        Ring2.Width = Ring2.Height = d * 0.66;
        Ring3.Width = Ring3.Height = d * 0.33;

        var lineBrush = ThemeRes.Brush(this, "MdLineBrush");
        var inkBrush = ThemeRes.Brush(this, "MdInkBrush");
        var aquaBrush = ThemeRes.Brush(this, "MdFlameBrush");

        CompassLayer.Children.Clear();
        var cross1 = new Line
        {
            X1 = 0, Y1 = r, X2 = d, Y2 = r,
            Stroke = lineBrush,
            StrokeThickness = 1,
            Opacity = 0.4,
        };
        var cross2 = new Line
        {
            X1 = r, Y1 = 0, X2 = r, Y2 = d,
            Stroke = lineBrush,
            StrokeThickness = 1,
            Opacity = 0.4,
        };
        CompassLayer.Children.Add(cross1);
        CompassLayer.Children.Add(cross2);

        foreach (var (label, dx, dy) in new (string, double, double)[]
        {
            ("N", r - 5, 6),
            ("E", d - 14, r - 7),
            ("S", r - 5, d - 18),
            ("W", 4, r - 7),
        })
        {
            var t = new TextBlock
            {
                Text = label,
                FontFamily = (FontFamily)Application.Current.Resources["MdMonoFontFamily"],
                FontSize = 9,
                Foreground = inkBrush,
                Opacity = 0.38,
            };
            Canvas.SetLeft(t, dx);
            Canvas.SetTop(t, dy);
            CompassLayer.Children.Add(t);
        }

        GridLayer.Children.Clear();
        if (Variant == "grid")
        {
            var step = 18;
            var gridColor = dark
                ? Color.FromArgb(0x38, 0x38, 0xBD, 0xF8)
                : Color.FromArgb(0x30, 0x02, 0x84, 0xC7);
            for (var x = 8; x < d - 8; x += step)
            for (var y = 8; y < d - 8; y += step)
            {
                var dx = x - r;
                var dy = y - r;
                if (Math.Sqrt(dx * dx + dy * dy) > r - 8) continue;
                var dot = new Ellipse
                {
                    Width = 2,
                    Height = 2,
                    Fill = new SolidColorBrush(gridColor),
                };
                Canvas.SetLeft(dot, x);
                Canvas.SetTop(dot, y);
                GridLayer.Children.Add(dot);
            }
        }

        SweepLayer.Children.Clear();
        SweepLayer.Width = d;
        SweepLayer.Height = d;
        SweepLayer.RenderTransformOrigin = new Windows.Foundation.Point(0.5, 0.5);

        var sweepR = dark ? (byte)0x38 : (byte)0x02;
        var sweepG = dark ? (byte)0xBD : (byte)0x84;
        var sweepB = dark ? (byte)0xF8 : (byte)0xC7;

        var sweep = new Line
        {
            X1 = r, Y1 = r, X2 = r, Y2 = 8,
            StrokeThickness = 2,
            Stroke = new LinearGradientBrush
            {
                StartPoint = new Windows.Foundation.Point(0, 1),
                EndPoint = new Windows.Foundation.Point(0, 0),
                GradientStops =
                {
                    new GradientStop { Color = Color.FromArgb(0x00, sweepR, sweepG, sweepB), Offset = 0 },
                    new GradientStop { Color = Color.FromArgb(0x66, sweepR, sweepG, sweepB), Offset = 0.55 },
                    new GradientStop { Color = Color.FromArgb(0xEB, sweepR, sweepG, sweepB), Offset = 1.0 },
                },
            },
        };
        SweepLayer.Children.Add(sweep);

        DotsLayer.Children.Clear();
        DotsLayer.Width = d;
        DotsLayer.Height = d;
        if (Devices is null) return;

        var max = r - 24;
        foreach (var dev in Devices)
        {
            var rad = dev.Angle * Math.PI / 180.0;
            var dist = dev.Dist * max;
            var cx = r + Math.Cos(rad) * dist;
            var cy = r + Math.Sin(rad) * dist;

            var selected = dev.Id == SelectedId;
            var haloColor = selected
                ? (dark ? Color.FromArgb(0x55, 0x22, 0xD3, 0xEE) : Color.FromArgb(0x44, 0x06, 0xB6, 0xD4))
                : (dark ? Color.FromArgb(0x44, 0x34, 0xD3, 0x99) : Color.FromArgb(0x38, 0x10, 0xB9, 0x81));
            var halo = new Ellipse
            {
                Width = 50, Height = 50,
                Fill = new SolidColorBrush(haloColor),
            };
            Canvas.SetLeft(halo, cx - 25);
            Canvas.SetTop(halo, cy - 25);
            DotsLayer.Children.Add(halo);

            var dotColor = selected
                ? (dark ? Color.FromArgb(0xFF, 0x22, 0xD3, 0xEE) : Color.FromArgb(0xFF, 0x06, 0xB6, 0xD4))
                : ParseHex(dev.ColorHex);
            var dot = new Button
            {
                Width = 36, Height = 36,
                CornerRadius = new CornerRadius(999),
                Background = new SolidColorBrush(dotColor),
                BorderBrush = new SolidColorBrush(Color.FromArgb(0xDD, 0xFF, 0xFF, 0xFF)),
                BorderThickness = new Thickness(1.6),
                Padding = new Thickness(0),
                Content = new TextBlock
                {
                    Text = dev.Initials,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    FontFamily = (FontFamily)Application.Current.Resources["MdDisplayFontFamily"],
                    FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
                    FontSize = 11,
                    Foreground = new SolidColorBrush(Color.FromArgb(0xFF, 0x0B, 0x19, 0x2C)),
                },
            };
            Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(dot, dev.Name);
            dot.Click += (_, _) => DeviceSelected?.Invoke(this, dev.Id);
            Canvas.SetLeft(dot, cx - 18);
            Canvas.SetTop(dot, cy - 18);
            DotsLayer.Children.Add(dot);

            var pill = new Border
            {
                CornerRadius = new CornerRadius(999),
                Background = ThemeRes.Brush(this, "MdCardBrush"),
                BorderBrush = ThemeRes.Brush(this, "MdCardRimBrush"),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(8, 3, 8, 3),
                Child = new TextBlock
                {
                    Text = dev.Name,
                    FontFamily = (FontFamily)Application.Current.Resources["MdBodyFontFamily"],
                    FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
                    FontSize = 11,
                    Foreground = inkBrush,
                },
            };
            pill.Tapped += (_, _) => DeviceSelected?.Invoke(this, dev.Id);
            Canvas.SetLeft(pill, cx + 22);
            Canvas.SetTop(pill, cy - 10);
            DotsLayer.Children.Add(pill);

            if (selected)
            {
                var ln = new Line
                {
                    X1 = r, Y1 = r,
                    X2 = cx, Y2 = cy,
                    Stroke = aquaBrush,
                    StrokeThickness = 1.4,
                    StrokeDashArray = new DoubleCollection { 4, 4 },
                    Opacity = 0.72,
                };
                DotsLayer.Children.Insert(0, ln);
            }
        }
    }

    private void StartSweep()
    {
        _sweepStory?.Stop();
        var anim = new DoubleAnimation
        {
            From = 0,
            To = 360,
            Duration = TimeSpan.FromSeconds(4.5),
            RepeatBehavior = RepeatBehavior.Forever,
        };
        Storyboard.SetTarget(anim, SweepRotate);
        Storyboard.SetTargetProperty(anim, "Angle");
        _sweepStory = new Storyboard();
        _sweepStory.Children.Add(anim);
        _sweepStory.Begin();
    }

    private static Color ParseHex(string hex)
    {
        if (string.IsNullOrEmpty(hex)) return Colors.LightSkyBlue;
        var s = hex.TrimStart('#');
        if (s.Length == 6) s = "FF" + s;
        if (s.Length != 8) return Colors.LightSkyBlue;
        return Color.FromArgb(
            Convert.ToByte(s.Substring(0, 2), 16),
            Convert.ToByte(s.Substring(2, 2), 16),
            Convert.ToByte(s.Substring(4, 2), 16),
            Convert.ToByte(s.Substring(6, 2), 16));
    }
}
