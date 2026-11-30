using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Text;
using System.Threading;
using System.Threading.Tasks;
using Microsoft.UI.Xaml.Media.Imaging;

namespace MeshDrop.Views.Controls;

/// <summary>
/// 聊天气泡与历史列表共享的异步预览与文件状态缓存：
/// 1. 文件存在性短时缓存（避免滚动/切换会话时在 UI 线程同步调用 File.Exists）；
/// 2. 图片缩略图内存 LRU（后台线程流式读取字节，跳过缓慢的 StorageFile COM 代理，限流解码）；
/// 3. 文本/代码摘要内存 LRU（后台读取前几 KB，二次切回 0ms 命中）。
/// </summary>
internal static class PreviewCache
{
    private const int MaxImageEntries = 64;
    private const int MaxSnippetEntries = 128;
    private const long MaxInlineImageBytes = 32L * 1024L * 1024L;
    private const long ExistsTtlMs = 8000;

    private static readonly ConcurrentDictionary<string, (bool Exists, long Tick)> s_existsCache =
        new(StringComparer.OrdinalIgnoreCase);

    private static readonly SemaphoreSlim s_ioGate = new(3, 3);

    private static readonly object s_imgLock = new();
    private static readonly Dictionary<(string Path, int Width), LinkedListNode<((string Path, int Width) Key, BitmapImage Image)>> s_imgMap = new();
    private static readonly LinkedList<((string Path, int Width) Key, BitmapImage Image)> s_imgLru = new();

    private static readonly object s_txtLock = new();
    private static readonly Dictionary<(string Path, int Bytes, int Lines), LinkedListNode<((string Path, int Bytes, int Lines) Key, string? Snippet)>> s_txtMap = new();
    private static readonly LinkedList<((string Path, int Bytes, int Lines) Key, string? Snippet)> s_txtLru = new();

    public static bool TryGetExists(string? path, out bool exists)
    {
        if (string.IsNullOrEmpty(path))
        {
            exists = false;
            return true;
        }
        if (s_existsCache.TryGetValue(path, out var entry)
            && Environment.TickCount64 - entry.Tick <= ExistsTtlMs)
        {
            exists = entry.Exists;
            return true;
        }
        exists = false;
        return false;
    }

    public static async Task<bool> CheckExistsAsync(string? path, CancellationToken ct)
    {
        if (string.IsNullOrEmpty(path)) return false;
        if (TryGetExists(path, out var cached)) return cached;

        var exists = await Task.Run(() =>
        {
            if (ct.IsCancellationRequested) return false;
            try { return File.Exists(path); }
            catch { return false; }
        }, ct).ConfigureAwait(false);

        if (!ct.IsCancellationRequested)
            s_existsCache[path] = (exists, Environment.TickCount64);
        return exists;
    }

    public static bool TryGetImage(string path, int decodeWidth, out BitmapImage? image)
    {
        var key = (path.ToLowerInvariant(), decodeWidth);
        lock (s_imgLock)
        {
            if (s_imgMap.TryGetValue(key, out var node))
            {
                s_imgLru.Remove(node);
                s_imgLru.AddFirst(node);
                image = node.Value.Image;
                return true;
            }
        }
        image = null;
        return false;
    }

    /// <summary>必须在 UI 线程调用并 await（BitmapImage 需绑定在 UI 线程）。</summary>
    public static async Task<BitmapImage?> GetImageAsync(string path, int decodeWidth, CancellationToken ct)
    {
        if (TryGetImage(path, decodeWidth, out var cached))
            return cached;

        byte[]? bytes = null;
        await s_ioGate.WaitAsync(ct);
        try
        {
            if (TryGetImage(path, decodeWidth, out cached))
                return cached;

            bytes = await Task.Run(() =>
            {
                if (ct.IsCancellationRequested) return null;
                try
                {
                    var fi = new FileInfo(path);
                    s_existsCache[path] = (fi.Exists, Environment.TickCount64);
                    if (!fi.Exists || fi.Length <= 0 || fi.Length > MaxInlineImageBytes)
                        return null;
                    using var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite, 32768);
                    var buf = new byte[fi.Length];
                    var offset = 0;
                    while (offset < buf.Length)
                    {
                        if (ct.IsCancellationRequested) return null;
                        var n = fs.Read(buf, offset, buf.Length - offset);
                        if (n <= 0) break;
                        offset += n;
                    }
                    return offset > 0 ? buf : null;
                }
                catch
                {
                    return null;
                }
            }, ct);
        }
        finally
        {
            s_ioGate.Release();
        }

        if (bytes is null || ct.IsCancellationRequested) return null;

        try
        {
            var bmp = new BitmapImage { DecodePixelWidth = decodeWidth };
            using var ms = new MemoryStream(bytes, writable: false);
            await bmp.SetSourceAsync(ms.AsRandomAccessStream());
            if (ct.IsCancellationRequested) return null;

            var key = (path.ToLowerInvariant(), decodeWidth);
            lock (s_imgLock)
            {
                if (s_imgMap.TryGetValue(key, out var existing))
                {
                    s_imgLru.Remove(existing);
                    s_imgLru.AddFirst(existing);
                    return existing.Value.Image;
                }
                var node = new LinkedListNode<((string Path, int Width) Key, BitmapImage Image)>((key, bmp));
                s_imgLru.AddFirst(node);
                s_imgMap[key] = node;
                while (s_imgMap.Count > MaxImageEntries && s_imgLru.Last is { } tail)
                {
                    s_imgLru.RemoveLast();
                    s_imgMap.Remove(tail.Value.Key);
                }
            }
            return bmp;
        }
        catch
        {
            return null;
        }
    }

    public static bool TryGetSnippet(string path, int maxBytes, int maxLines, out string? snippet)
    {
        var key = (path.ToLowerInvariant(), maxBytes, maxLines);
        lock (s_txtLock)
        {
            if (s_txtMap.TryGetValue(key, out var node))
            {
                s_txtLru.Remove(node);
                s_txtLru.AddFirst(node);
                snippet = node.Value.Snippet;
                return true;
            }
        }
        snippet = null;
        return false;
    }

    public static async Task<string?> GetSnippetAsync(string path, int maxBytes, int maxLines, CancellationToken ct)
    {
        if (TryGetSnippet(path, maxBytes, maxLines, out var cached))
            return cached;

        await s_ioGate.WaitAsync(ct);
        try
        {
            if (TryGetSnippet(path, maxBytes, maxLines, out cached))
                return cached;

            var snippet = await Task.Run(() =>
            {
                if (ct.IsCancellationRequested) return null;
                try
                {
                    if (!File.Exists(path))
                    {
                        s_existsCache[path] = (false, Environment.TickCount64);
                        return null;
                    }
                    s_existsCache[path] = (true, Environment.TickCount64);
                    var buf = new byte[maxBytes];
                    int read;
                    using (var fs = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite))
                    {
                        read = fs.Read(buf, 0, maxBytes);
                    }
                    if (read <= 0 || Array.IndexOf(buf, (byte)0, 0, read) >= 0)
                        return null;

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
                    var res = sb.ToString();
                    if (res.Length > 480) res = res[..480] + "…";
                    else if (lines.Length > maxLines || read == maxBytes) res += "\n…";
                    return res;
                }
                catch
                {
                    return null;
                }
            }, ct);

            if (ct.IsCancellationRequested) return null;

            var key = (path.ToLowerInvariant(), maxBytes, maxLines);
            lock (s_txtLock)
            {
                if (!s_txtMap.ContainsKey(key))
                {
                    var node = new LinkedListNode<((string Path, int Bytes, int Lines) Key, string? Snippet)>((key, snippet));
                    s_txtLru.AddFirst(node);
                    s_txtMap[key] = node;
                    while (s_txtMap.Count > MaxSnippetEntries && s_txtLru.Last is { } tail)
                    {
                        s_txtLru.RemoveLast();
                        s_txtMap.Remove(tail.Value.Key);
                    }
                }
            }
            return snippet;
        }
        finally
        {
            s_ioGate.Release();
        }
    }
}
