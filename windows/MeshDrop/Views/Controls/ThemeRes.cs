using System.Collections.Generic;
using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;

namespace MeshDrop.Views.Controls;

/// <summary>
/// Safe theme-aware resource brush lookup across MergedDictionaries and Light/Dark ThemeDictionaries.
/// Uses an O(1) per-theme brush cache and reverse MergedDictionaries lookup to avoid traversing
/// WinUI's massive XamlControlsResources dictionary on every control render.
/// </summary>
public static class ThemeRes
{
    private static readonly Dictionary<(bool IsDark, string Key), Brush> s_cache = new();
    private static readonly SolidColorBrush s_transparent = new(Colors.Transparent);

    public static Visibility VisibleIf(bool condition) =>
        condition ? Visibility.Visible : Visibility.Collapsed;

    public static bool IsDark(FrameworkElement? fe)
    {
        if (fe is not null)
        {
            if (fe.ActualTheme == ElementTheme.Dark) return true;
            if (fe.ActualTheme == ElementTheme.Light) return false;
        }
        return Application.Current.RequestedTheme == ApplicationTheme.Dark;
    }

    public static Brush Brush(FrameworkElement? fe, string key)
    {
        var dark = IsDark(fe);
        var cacheKey = (dark, key);
        if (s_cache.TryGetValue(cacheKey, out var cached))
            return cached;

        var themeKey = dark ? "Dark" : "Light";
        var found = FindBrush(Application.Current.Resources, key, themeKey);
        if (found is not null)
        {
            s_cache[cacheKey] = found;
            return found;
        }

        try
        {
            if (Application.Current.Resources[key] is Brush b)
            {
                s_cache[cacheKey] = b;
                return b;
            }
        }
        catch { }

        return s_transparent;
    }

    private static Brush? FindBrush(ResourceDictionary? dict, string key, string themeKey)
    {
        if (dict is null) return null;
        if (dict.ThemeDictionaries.TryGetValue(themeKey, out var active) && active is ResourceDictionary ad)
        {
            var r = FindBrush(ad, key, themeKey);
            if (r is not null) return r;
        }
        if (dict.ContainsKey(key) && dict[key] is Brush b) return b;

        // 逆序遍历 MergedDictionaries：项目自身的 Theme/Generic.xaml 位于末尾，
        // 避免先遍历庞大的 XamlControlsResources 造成毫秒级 UI 线程阻塞。
        var merged = dict.MergedDictionaries;
        for (var i = merged.Count - 1; i >= 0; i--)
        {
            var r = FindBrush(merged[i], key, themeKey);
            if (r is not null) return r;
        }
        return null;
    }
}
