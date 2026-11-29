using Microsoft.UI;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;

namespace MeshDrop.Views.Controls;

/// <summary>
/// Safe theme-aware resource brush lookup across MergedDictionaries and Light/Dark ThemeDictionaries.
/// </summary>
public static class ThemeRes
{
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
        var themeKey = IsDark(fe) ? "Dark" : "Light";
        var found = FindBrush(Application.Current.Resources, key, themeKey);
        if (found is not null) return found;
        try
        {
            if (Application.Current.Resources[key] is Brush b) return b;
        }
        catch { }
        return new SolidColorBrush(Colors.Transparent);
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
        foreach (var md in dict.MergedDictionaries)
        {
            var r = FindBrush(md, key, themeKey);
            if (r is not null) return r;
        }
        return null;
    }
}
