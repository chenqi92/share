using System.Collections.ObjectModel;
using CommunityToolkit.Mvvm.ComponentModel;
using MeshDrop.Mock;
using MeshDrop.Models;
using MeshDrop.Transport;
using Microsoft.UI.Xaml;

namespace MeshDrop.ViewModels;

public sealed partial class HistoryViewModel : ObservableObject
{
    private readonly ShareEngine _engine = ShareEngine.Shared;

    public ObservableCollection<MockHistory> Items { get; }

    // 剪贴板历史：实时投影引擎收到的 ClipboardInbox（最新在前，引擎已在 UI 线程维护）。
    public ObservableCollection<MockClipboard> Clipboard { get; }

    public string TodayLabel => I18n.T("history.todayLabelFormat", Items.Count);
    public string YesterdayLabel => I18n.T("history.earlierDivider");
    public string ClipboardLabel => I18n.T("history.clipboardLabelFormat", Clipboard.Count);
    public Visibility ClipboardSectionVisibility => Clipboard.Count > 0 ? Visibility.Visible : Visibility.Collapsed;

    public HistoryViewModel()
    {
        Items = new ProjectedCollection<HistoryItem, MockHistory>(
            _engine.History, h => h.ToMock());
        Items.CollectionChanged += (_, _) =>
        {
            OnPropertyChanged(nameof(TodayLabel));
        };

        Clipboard = new ProjectedCollection<ClipboardEntry, MockClipboard>(
            _engine.ClipboardInbox, e => e.ToMock());
        Clipboard.CollectionChanged += (_, _) =>
        {
            OnPropertyChanged(nameof(ClipboardLabel));
            OnPropertyChanged(nameof(ClipboardSectionVisibility));
        };
    }
}
