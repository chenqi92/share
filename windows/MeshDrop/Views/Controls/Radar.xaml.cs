using System;
using System.Collections.Generic;
using System.Linq;
using MeshDrop.Mock;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Animation;
using Microsoft.UI.Xaml.Shapes;
using Windows.ApplicationModel.DataTransfer;
using Windows.Foundation;
using Windows.Storage;
using Windows.UI;

namespace MeshDrop.Views.Controls;

public sealed partial class Radar : UserControl
{
    public static readonly DependencyProperty DiameterProperty = DependencyProperty.Register(
        nameof(Diameter), typeof(double), typeof(Radar),
        new PropertyMetadata(388.0, (d, _) => ((Radar)d).Rebuild()));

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
    public event EventHandler<string>? DeviceActivated;
    public event EventHandler<(string DeviceId, IReadOnlyList<StorageFile> Files)>? FilesDroppedOnDevice;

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
            UpdateSweepLifecycle();
        };
        ActualThemeChanged += (_, _) => Rebuild();
        Unloaded += (_, _) =>
        {
            engine.PropertyChanged -= OnEnginePropertyChanged;
            _sweepStory?.Stop();
        };
        RegisterPropertyChangedCallback(VisibilityProperty, (_, _) => UpdateSweepLifecycle());
    }

    private void OnEnginePropertyChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e)
    {
        if (e.PropertyName == nameof(MeshDrop.Transport.ShareEngine.LocalIp))
            CenterIp.Text = MeshDrop.Transport.ShareEngine.Shared.LocalIp;
    }

    private void UpdateSweepLifecycle()
    {
        if (IsLoaded && Visibility == Visibility.Visible)
            StartSweep();
        else
            _sweepStory?.Stop();
    }

    internal void Rebuild()
    {
        if (GridLayer is null) return;

        var dark = ThemeRes.IsDark(this);
        var d = Diameter;
        Root.Width = d;
        Root.Height = d;
        var r = d / 2.0;
        var outerRadius = Math.Max(40, r - 24);

        // 1. 径向渐变环境光晕（消除旧版实色圆盘突兀边界）
        GlowDisc.Width = GlowDisc.Height = outerRadius * 2;
        var glowBrush = new RadialGradientBrush
        {
            Center = new Point(0.5, 0.5),
            GradientOrigin = new Point(0.5, 0.5),
            RadiusX = 0.5,
            RadiusY = 0.5,
        };
        if (dark)
        {
            glowBrush.GradientStops.Add(new GradientStop { Color = Color.FromArgb(0x2E, 0x38, 0xBD, 0xF8), Offset = 0.0 });
            glowBrush.GradientStops.Add(new GradientStop { Color = Color.FromArgb(0x10, 0x38, 0xBD, 0xF8), Offset = 0.58 });
            glowBrush.GradientStops.Add(new GradientStop { Color = Color.FromArgb(0x00, 0x38, 0xBD, 0xF8), Offset = 1.0 });
        }
        else
        {
            glowBrush.GradientStops.Add(new GradientStop { Color = Color.FromArgb(0x22, 0x02, 0x84, 0xC7), Offset = 0.0 });
            glowBrush.GradientStops.Add(new GradientStop { Color = Color.FromArgb(0x0B, 0x0E, 0xA5, 0xE9), Offset = 0.58 });
            glowBrush.GradientStops.Add(new GradientStop { Color = Color.FromArgb(0x00, 0x0E, 0xA5, 0xE9), Offset = 1.0 });
        }
        GlowDisc.Fill = glowBrush;

        // 2. 三层渐变同心环（对齐 macOS 0.34 / 0.67 / 1.0 比例）
        Ring1.Width = Ring1.Height = outerRadius * 2.0;
        Ring2.Width = Ring2.Height = outerRadius * 2.0 * 0.67;
        Ring3.Width = Ring3.Height = outerRadius * 2.0 * 0.34;

        var ringStroke = new LinearGradientBrush
        {
            StartPoint = new Point(0, 0),
            EndPoint = new Point(1, 1),
        };
        if (dark)
        {
            ringStroke.GradientStops.Add(new GradientStop { Color = Color.FromArgb(0x42, 0x38, 0xBD, 0xF8), Offset = 0.0 });
            ringStroke.GradientStops.Add(new GradientStop { Color = Color.FromArgb(0x1C, 0xFF, 0xFF, 0xFF), Offset = 1.0 });
        }
        else
        {
            ringStroke.GradientStops.Add(new GradientStop { Color = Color.FromArgb(0x3A, 0x02, 0x84, 0xC7), Offset = 0.0 });
            ringStroke.GradientStops.Add(new GradientStop { Color = Color.FromArgb(0x18, 0x0F, 0x29, 0x42), Offset = 1.0 });
        }
        Ring1.Stroke = ringStroke;
        Ring2.Stroke = ringStroke;
        Ring3.Stroke = ringStroke;

        var inkBrush = ThemeRes.Brush(this, "MdInkBrush");
        var aquaBrush = ThemeRes.Brush(this, "MdLimeBrush");

        GridLayer.Children.Clear();
        if (Variant == "grid")
        {
            var step = 22;
            var gridColor = dark
                ? Color.FromArgb(0x28, 0x38, 0xBD, 0xF8)
                : Color.FromArgb(0x20, 0x02, 0x84, 0xC7);
            var dotFill = new SolidColorBrush(gridColor);
            for (var x = 16; x < d - 16; x += step)
            for (var y = 16; y < d - 16; y += step)
            {
                var dx = x - r;
                var dy = y - r;
                if (Math.Sqrt(dx * dx + dy * dy) > outerRadius) continue;
                var dot = new Ellipse { Width = 2, Height = 2, Fill = dotFill };
                Canvas.SetLeft(dot, x);
                Canvas.SetTop(dot, y);
                GridLayer.Children.Add(dot);
            }
        }

        // 3. 55° 扇形扫描锥 + 前缘光束（替代旧版孤立单细线）
        SweepLayer.Children.Clear();
        SweepLayer.Width = d;
        SweepLayer.Height = d;
        SweepLayer.RenderTransformOrigin = new Point(0.5, 0.5);

        var sweepR = dark ? (byte)0x38 : (byte)0x02;
        var sweepG = dark ? (byte)0xBD : (byte)0x84;
        var sweepB = dark ? (byte)0xF8 : (byte)0xC7;

        const double sectorDeg = 55.0;
        var startRad = (-90.0 - sectorDeg) * Math.PI / 180.0;
        var arcStart = new Point(r + Math.Cos(startRad) * outerRadius, r + Math.Sin(startRad) * outerRadius);
        var arcEnd = new Point(r, r - outerRadius);

        var fig = new PathFigure { StartPoint = new Point(r, r), IsClosed = true, IsFilled = true };
        fig.Segments.Add(new LineSegment { Point = arcStart });
        fig.Segments.Add(new ArcSegment
        {
            Point = arcEnd,
            Size = new Size(outerRadius, outerRadius),
            SweepDirection = SweepDirection.Clockwise,
            IsLargeArc = false,
        });
        var sectorGeo = new PathGeometry();
        sectorGeo.Figures.Add(fig);

        var sectorFill = new LinearGradientBrush
        {
            StartPoint = new Point(0, 0.45),
            EndPoint = new Point(1, 0.15),
        };
        sectorFill.GradientStops.Add(new GradientStop { Color = Color.FromArgb(0x00, sweepR, sweepG, sweepB), Offset = 0.0 });
        sectorFill.GradientStops.Add(new GradientStop { Color = Color.FromArgb(dark ? (byte)0x12 : (byte)0x0E, sweepR, sweepG, sweepB), Offset = 0.45 });
        sectorFill.GradientStops.Add(new GradientStop { Color = Color.FromArgb(dark ? (byte)0x34 : (byte)0x28, sweepR, sweepG, sweepB), Offset = 1.0 });

        SweepLayer.Children.Add(new Path
        {
            Data = sectorGeo,
            Fill = sectorFill,
        });

        var leadLine = new Line
        {
            X1 = r,
            Y1 = r - 30,
            X2 = r,
            Y2 = r - outerRadius,
            StrokeThickness = 1.5,
            Stroke = new LinearGradientBrush
            {
                StartPoint = new Point(0, 1),
                EndPoint = new Point(0, 0),
                GradientStops =
                {
                    new GradientStop { Color = Color.FromArgb(0x18, sweepR, sweepG, sweepB), Offset = 0.0 },
                    new GradientStop { Color = Color.FromArgb(0xB8, sweepR, sweepG, sweepB), Offset = 1.0 },
                },
            },
        };
        SweepLayer.Children.Add(leadLine);

        var tipDot = new Ellipse
        {
            Width = 5,
            Height = 5,
            Fill = new SolidColorBrush(Color.FromArgb(0xD8, sweepR, sweepG, sweepB)),
        };
        Canvas.SetLeft(tipDot, r - 2.5);
        Canvas.SetTop(tipDot, r - outerRadius - 2.5);
        SweepLayer.Children.Add(tipDot);

        // 4. 设备节点渲染（支持点击选中、双击进会话、拖拽文件直接投递）
        DotsLayer.Children.Clear();
        DotsLayer.Width = d;
        DotsLayer.Height = d;
        if (Devices is null || Devices.Count == 0) return;

        foreach (var dev in Devices)
        {
            var rad = (dev.Angle - 90.0) * Math.PI / 180.0;
            var dist = Math.Clamp(dev.Dist, 0.52, 0.78) * outerRadius;
            var cx = r + Math.Cos(rad) * dist;
            var cy = r + Math.Sin(rad) * dist;

            var selected = dev.Id == SelectedId;
            if (selected)
            {
                var ln = new Line
                {
                    X1 = r,
                    Y1 = r,
                    X2 = cx,
                    Y2 = cy,
                    Stroke = aquaBrush,
                    StrokeThickness = 1.3,
                    StrokeDashArray = new DoubleCollection { 4, 4 },
                    Opacity = 0.62,
                };
                DotsLayer.Children.Add(ln);
            }

            var haloColor = selected
                ? (dark ? Color.FromArgb(0x46, 0x38, 0xBD, 0xF8) : Color.FromArgb(0x32, 0x0E, 0xA5, 0xE9))
                : (dark ? Color.FromArgb(0x28, 0x34, 0xD3, 0x99) : Color.FromArgb(0x20, 0x10, 0xB9, 0x81));

            var nodeStack = new StackPanel
            {
                Spacing = 5,
                Width = 116,
                HorizontalAlignment = HorizontalAlignment.Center,
                AllowDrop = true,
            };

            var avatarHost = new Grid
            {
                Width = 50,
                Height = 50,
                HorizontalAlignment = HorizontalAlignment.Center,
            };
            var halo = new Ellipse
            {
                Width = 50,
                Height = 50,
                Fill = new SolidColorBrush(haloColor),
            };
            avatarHost.Children.Add(halo);

            var dotColor = ParseHex(dev.ColorHex);
            var dotBtn = new Button
            {
                Style = (Style)Application.Current.Resources["MdOverlayPillButtonStyle"],
                Width = 38,
                Height = 38,
                CornerRadius = new CornerRadius(19),
                Background = new SolidColorBrush(dotColor),
                BorderBrush = selected
                    ? aquaBrush
                    : new SolidColorBrush(Color.FromArgb(0xE0, 0xFF, 0xFF, 0xFF)),
                BorderThickness = new Thickness(selected ? 2.2 : 1.5),
                Padding = new Thickness(0),
                HorizontalAlignment = HorizontalAlignment.Center,
                VerticalAlignment = VerticalAlignment.Center,
                Content = new TextBlock
                {
                    Text = dev.Initials,
                    HorizontalAlignment = HorizontalAlignment.Center,
                    VerticalAlignment = VerticalAlignment.Center,
                    FontFamily = (FontFamily)Application.Current.Resources["MdDisplayFontFamily"],
                    FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
                    FontSize = 12,
                    Foreground = new SolidColorBrush(Color.FromArgb(0xFF, 0x0B, 0x19, 0x2C)),
                },
            };
            Microsoft.UI.Xaml.Automation.AutomationProperties.SetName(dotBtn, dev.Name);
            ToolTipService.SetToolTip(dotBtn, dev.Name);

            var devId = dev.Id;
            dotBtn.Click += (_, _) => DeviceSelected?.Invoke(this, devId);
            dotBtn.DoubleTapped += (_, e) =>
            {
                e.Handled = true;
                DeviceActivated?.Invoke(this, devId);
            };
            avatarHost.Children.Add(dotBtn);
            nodeStack.Children.Add(avatarHost);

            var pill = new Border
            {
                Height = 22,
                CornerRadius = new CornerRadius(11),
                Background = ThemeRes.Brush(this, "MdCardStrongBrush"),
                BorderBrush = selected ? aquaBrush : ThemeRes.Brush(this, "MdCardRimBrush"),
                BorderThickness = new Thickness(1),
                Padding = new Thickness(10, 0, 10, 0),
                HorizontalAlignment = HorizontalAlignment.Center,
                MaxWidth = 114,
                Child = new TextBlock
                {
                    Text = dev.Name,
                    FontFamily = (FontFamily)Application.Current.Resources["MdBodyFontFamily"],
                    FontWeight = Microsoft.UI.Text.FontWeights.SemiBold,
                    FontSize = 11,
                    Foreground = inkBrush,
                    VerticalAlignment = VerticalAlignment.Center,
                    TextTrimming = TextTrimming.CharacterEllipsis,
                },
            };
            pill.Tapped += (_, _) => DeviceSelected?.Invoke(this, devId);
            pill.DoubleTapped += (_, e) =>
            {
                e.Handled = true;
                DeviceActivated?.Invoke(this, devId);
            };
            nodeStack.Children.Add(pill);

            nodeStack.DragOver += (_, e) =>
            {
                if (e.DataView.Contains(StandardDataFormats.StorageItems))
                {
                    e.AcceptedOperation = DataPackageOperation.Copy;
                    halo.Opacity = 1.0;
                }
                else
                {
                    e.AcceptedOperation = DataPackageOperation.None;
                }
            };
            nodeStack.DragLeave += (_, _) => halo.Opacity = 1.0;
            nodeStack.Drop += async (_, e) =>
            {
                if (!e.DataView.Contains(StandardDataFormats.StorageItems)) return;
                var def = e.GetDeferral();
                try
                {
                    var items = await e.DataView.GetStorageItemsAsync();
                    var files = items.OfType<StorageFile>().Where(f => !string.IsNullOrEmpty(f.Path)).ToList();
                    if (files.Count > 0)
                        FilesDroppedOnDevice?.Invoke(this, (devId, files));
                }
                catch { }
                finally { def.Complete(); }
            };

            Canvas.SetLeft(nodeStack, cx - 58);
            Canvas.SetTop(nodeStack, cy - 25);
            DotsLayer.Children.Add(nodeStack);
        }
    }

    private void StartSweep()
    {
        _sweepStory?.Stop();
        var anim = new DoubleAnimation
        {
            From = 0,
            To = 360,
            Duration = TimeSpan.FromSeconds(6.5),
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
