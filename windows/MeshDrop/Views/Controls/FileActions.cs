using System;
using System.Diagnostics;
using System.IO;
using System.Text;
using System.Threading.Tasks;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.ApplicationModel.DataTransfer;
using Windows.Storage;
using Windows.Storage.Pickers;
using Windows.System;

namespace MeshDrop.Views.Controls;

/// <summary>
/// 传输文件的落地操作与内联预览辅助：打开、在资源管理器中定位、复制、转存与轻量预览。
/// 文件不存在（路径为空、已被移动/删除）时静默忽略，绝不抛异常。
/// </summary>
public static class FileActions
{
    private static bool _previewOpen;

    public static bool Exists(string? path) => !string.IsNullOrEmpty(path) && File.Exists(path);

    public static string NormalizeExt(string? extOrPath)
    {
        if (string.IsNullOrWhiteSpace(extOrPath)) return "";
        var s = extOrPath.Trim();
        if (s.Contains('.') && !s.StartsWith('.'))
            s = Path.GetExtension(s);
        return s.TrimStart('.').ToLowerInvariant();
    }

    public static bool IsImage(string? extOrPath) =>
        NormalizeExt(extOrPath) is "png" or "jpg" or "jpeg" or "gif" or "webp" or "bmp" or "ico" or "tif" or "tiff";

    public static bool IsTextOrCode(string? extOrPath) =>
        NormalizeExt(extOrPath) is "md" or "markdown" or "txt" or "json" or "toml" or "yaml" or "yml"
            or "rs" or "py" or "js" or "ts" or "tsx" or "jsx" or "c" or "cpp" or "h" or "hpp"
            or "cs" or "go" or "java" or "kt" or "swift" or "sh" or "ps1" or "css" or "html"
            or "xml" or "csv" or "log" or "ini" or "conf" or "sql";

    public static bool IsVideo(string? extOrPath) =>
        NormalizeExt(extOrPath) is "mp4" or "mov" or "mkv" or "webm" or "m4v" or "avi";

    public static bool IsAudio(string? extOrPath) =>
        NormalizeExt(extOrPath) is "mp3" or "wav" or "flac" or "m4a" or "ogg" or "aac" or "opus";

    public static bool IsPdf(string? extOrPath) =>
        NormalizeExt(extOrPath) is "pdf";

    public static string MediaGlyph(string? extOrPath)
    {
        if (IsImage(extOrPath)) return "\uEB9F";
        if (IsVideo(extOrPath)) return "\uE768";
        if (IsAudio(extOrPath)) return "\uE8D6";
        if (IsTextOrCode(extOrPath)) return "\uE943";
        return "\uE8A5";
    }

    /// <summary>读取文本/代码文件前几 KB 的 UTF-8 摘要用于气泡与历史卡片内联展示。</summary>
    public static async Task<string?> ReadTextSnippetAsync(string? path, int maxBytes = 2048, int maxLines = 8)
    {
        if (!Exists(path)) return null;
        try
        {
            var buf = new byte[maxBytes];
            int read;
            using (var fs = new FileStream(path!, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
            {
                read = await fs.ReadAsync(buf.AsMemory(0, maxBytes));
            }
            if (read <= 0) return null;
            if (Array.IndexOf(buf, (byte)0, 0, read) >= 0) return null;

            var raw = Encoding.UTF8.GetString(buf, 0, read).TrimStart('\uFEFF').Replace("\r\n", "\n").Trim();
            if (string.IsNullOrEmpty(raw)) return null;

            var lines = raw.Split('\n');
            var sb = new StringBuilder();
            var count = Math.Min(lines.Length, maxLines);
            for (var i = 0; i < count; i++)
            {
                if (i > 0) sb.Append('\n');
                sb.Append(lines[i]);
            }
            var snippet = sb.ToString();
            if (snippet.Length > 480)
                snippet = snippet[..480] + "…";
            else if (lines.Length > maxLines || read == maxBytes)
                snippet += "\n…";
            return snippet;
        }
        catch
        {
            return null;
        }
    }

    public static async Task PreviewAsync(string? path, XamlRoot? root)
    {
        if (!Exists(path)) return;
        if (root is null || _previewOpen)
        {
            if (root is null) Open(path);
            return;
        }

        if (IsImage(path))
        {
            _previewOpen = true;
            try
            {
                var file = await StorageFile.GetFileFromPathAsync(path);
                using var stream = await file.OpenReadAsync();
                var bitmap = new BitmapImage { DecodePixelWidth = 1600 };
                await bitmap.SetSourceAsync(stream);
                var dialog = new ContentDialog
                {
                    Title = file.Name,
                    XamlRoot = root,
                    Content = new Image
                    {
                        Source = bitmap,
                        Stretch = Stretch.Uniform,
                        MaxHeight = Math.Max(160, Math.Min(640, root.Size.Height - 220)),
                    },
                    PrimaryButtonText = I18n.T("file.open"),
                    CloseButtonText = I18n.T("file.close"),
                    DefaultButton = ContentDialogButton.Close,
                };
                if (await dialog.ShowAsync() == ContentDialogResult.Primary)
                    Open(path);
            }
            catch
            {
                Open(path);
            }
            finally { _previewOpen = false; }
            return;
        }

        if (IsTextOrCode(path))
        {
            _previewOpen = true;
            try
            {
                var snippet = await ReadTextSnippetAsync(path, maxBytes: 65536, maxLines: 240);
                if (string.IsNullOrEmpty(snippet))
                {
                    Open(path);
                    return;
                }
                var dialog = new ContentDialog
                {
                    Title = Path.GetFileName(path),
                    XamlRoot = root,
                    Content = new ScrollViewer
                    {
                        MaxHeight = Math.Max(200, Math.Min(560, root.Size.Height - 240)),
                        Content = new TextBlock
                        {
                            Text = snippet,
                            IsTextSelectionEnabled = true,
                            TextWrapping = TextWrapping.Wrap,
                            FontFamily = new FontFamily("Cascadia Mono, Consolas, monospace"),
                            FontSize = 12,
                        },
                    },
                    PrimaryButtonText = I18n.T("file.open"),
                    CloseButtonText = I18n.T("file.close"),
                    DefaultButton = ContentDialogButton.Close,
                };
                if (await dialog.ShowAsync() == ContentDialogResult.Primary)
                    Open(path);
            }
            catch
            {
                Open(path);
            }
            finally { _previewOpen = false; }
            return;
        }

        Open(path);
    }

    /// <summary>用系统默认程序打开文件。</summary>
    public static async void Open(string? path)
    {
        if (!Exists(path)) return;
        try
        {
            var file = await StorageFile.GetFileFromPathAsync(path);
            await Launcher.LaunchFileAsync(file);
        }
        catch { }
    }

    /// <summary>在资源管理器中打开并选中该文件。</summary>
    public static void Reveal(string? path)
    {
        if (!Exists(path)) return;
        try
        {
            Process.Start(new ProcessStartInfo("explorer.exe", $"/select,\"{path}\"") { UseShellExecute = true });
        }
        catch { }
    }

    /// <summary>复制文件内容（小文本）或文件对象到系统剪贴板。</summary>
    public static async void CopyFileOrText(string? path)
    {
        if (!Exists(path)) return;
        try
        {
            if (IsTextOrCode(path) && new FileInfo(path!).Length <= 262_144)
            {
                var content = await File.ReadAllTextAsync(path!);
                var textPkg = new DataPackage();
                textPkg.SetText(content);
                Clipboard.SetContent(textPkg);
                return;
            }

            var file = await StorageFile.GetFileFromPathAsync(path);
            var dp = new DataPackage { RequestedOperation = DataPackageOperation.Copy };
            dp.SetStorageItems(new IStorageItem[] { file });
            Clipboard.SetContent(dp);
        }
        catch { }
    }

    /// <summary>转存：选一个文件夹，把文件复制过去（重名自动改名）。</summary>
    public static async void SaveCopy(string? path)
    {
        if (!Exists(path)) return;
        if (App.MainWindow is not { } window) return;
        try
        {
            var src = await StorageFile.GetFileFromPathAsync(path);
            var picker = new FolderPicker { SuggestedStartLocation = PickerLocationId.DocumentsLibrary };
            picker.FileTypeFilter.Add("*");
            var hwnd = WinRT.Interop.WindowNative.GetWindowHandle(window);
            WinRT.Interop.InitializeWithWindow.Initialize(picker, hwnd);

            var folder = await picker.PickSingleFolderAsync();
            if (folder is null) return;
            await src.CopyAsync(folder, src.Name, NameCollisionOption.GenerateUniqueName);
        }
        catch { }
    }
}
