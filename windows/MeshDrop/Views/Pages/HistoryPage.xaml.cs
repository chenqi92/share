using System;
using System.Collections.Generic;
using System.Collections.ObjectModel;
using System.Collections.Specialized;
using MeshDrop.Mock;
using MeshDrop.ViewModels;
using MeshDrop.Views.Controls;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;

namespace MeshDrop.Views.Pages;

public sealed partial class HistoryPage : UserControl
{
    private const int PageSize = 30;

    public HistoryViewModel ViewModel { get; }
    public ObservableCollection<MockHistory> FilteredItems { get; } = new();

    private readonly List<MockHistory> _matchedAll = new();
    private string _activeFilter = "all";
    private bool _dirty = true;
    private bool _loadingMore;
    private ScrollViewer? _scroller;

    public HistoryPage()
    {
        ViewModel = new HistoryViewModel();
        InitializeComponent();

        FilterAll.Text = I18n.T("history.filterAll.Text");
        FilterFile.Text = I18n.T("history.filterFile.Text");
        FilterImage.Text = I18n.T("history.filterImage.Text");
        FilterText.Text = I18n.T("history.filterText.Text");

        ViewModel.Items.CollectionChanged += OnSourceItemsChanged;
        Loaded += OnLoaded;
        RegisterPropertyChangedCallback(VisibilityProperty, (_, _) =>
        {
            if (Visibility == Visibility.Visible && _dirty)
                RebuildFiltered();
        });
    }

    private void OnLoaded(object sender, RoutedEventArgs e)
    {
        if (_scroller is null)
        {
            _scroller = FindScrollViewer(HistoryList);
            if (_scroller is not null)
                _scroller.ViewChanged += OnScrollerViewChanged;
        }
        if (Visibility == Visibility.Visible && _dirty)
            RebuildFiltered();
    }

    private static ScrollViewer? FindScrollViewer(DependencyObject root)
    {
        var count = VisualTreeHelper.GetChildrenCount(root);
        for (var i = 0; i < count; i++)
        {
            var child = VisualTreeHelper.GetChild(root, i);
            if (child is ScrollViewer sv) return sv;
            var nested = FindScrollViewer(child);
            if (nested is not null) return nested;
        }
        return null;
    }

    private void OnScrollerViewChanged(object? sender, ScrollViewerViewChangedEventArgs e)
    {
        if (sender is not ScrollViewer sv || _loadingMore) return;
        if (sv.ScrollableHeight > 0 && sv.ScrollableHeight - sv.VerticalOffset < 180 && FilteredItems.Count < _matchedAll.Count)
        {
            AppendNextPage();
        }
    }

    private bool MatchesFilter(MockHistory item) => _activeFilter switch
    {
        "file" => item.Kind == MockHistoryKind.File && !FileActions.IsImage(item.Ext ?? item.LocalPath),
        "image" => item.Kind == MockHistoryKind.Image || (item.Kind == MockHistoryKind.File && FileActions.IsImage(item.Ext ?? item.LocalPath)),
        "text" => item.Kind == MockHistoryKind.Text,
        _ => true,
    };

    private void OnSourceItemsChanged(object? sender, NotifyCollectionChangedEventArgs e)
    {
        // 页面处于隐藏态时仅标记脏位，切换会话或后台收发消息时零 UI 开销！
        if (Visibility != Visibility.Visible)
        {
            _dirty = true;
            return;
        }

        switch (e.Action)
        {
            case NotifyCollectionChangedAction.Add when e.NewItems is not null:
            {
                var insertTop = e.NewStartingIndex == 0;
                foreach (MockHistory added in e.NewItems)
                {
                    if (!MatchesFilter(added)) continue;
                    if (insertTop)
                    {
                        _matchedAll.Insert(0, added);
                        FilteredItems.Insert(0, added);
                    }
                    else
                    {
                        _matchedAll.Add(added);
                        if (FilteredItems.Count < PageSize)
                            FilteredItems.Add(added);
                    }
                }
                UpdateFooter();
                return;
            }
            case NotifyCollectionChangedAction.Replace when e.NewItems is not null:
            {
                foreach (MockHistory updated in e.NewItems)
                {
                    var mIdx = _matchedAll.FindIndex(x => string.Equals(x.Id, updated.Id, StringComparison.Ordinal));
                    var matches = MatchesFilter(updated);
                    if (mIdx >= 0)
                    {
                        if (matches) _matchedAll[mIdx] = updated;
                        else _matchedAll.RemoveAt(mIdx);
                    }
                    for (var i = 0; i < FilteredItems.Count; i++)
                    {
                        if (string.Equals(FilteredItems[i].Id, updated.Id, StringComparison.Ordinal))
                        {
                            if (matches) FilteredItems[i] = updated;
                            else FilteredItems.RemoveAt(i);
                            break;
                        }
                    }
                }
                UpdateFooter();
                return;
            }
            case NotifyCollectionChangedAction.Remove when e.OldItems is not null:
            {
                foreach (MockHistory removed in e.OldItems)
                {
                    _matchedAll.RemoveAll(x => string.Equals(x.Id, removed.Id, StringComparison.Ordinal));
                    for (var i = FilteredItems.Count - 1; i >= 0; i--)
                    {
                        if (string.Equals(FilteredItems[i].Id, removed.Id, StringComparison.Ordinal))
                        {
                            FilteredItems.RemoveAt(i);
                            break;
                        }
                    }
                }
                if (FilteredItems.Count < PageSize && FilteredItems.Count < _matchedAll.Count)
                    AppendNextPage();
                else
                    UpdateFooter();
                return;
            }
        }

        RebuildFiltered();
    }

    private void SetFilter(string filter)
    {
        _activeFilter = filter;
        FilterAll.Tone = filter == "all" ? ChipToneName.Ink : ChipToneName.Outline;
        FilterFile.Tone = filter == "file" ? ChipToneName.Ink : ChipToneName.Outline;
        FilterImage.Tone = filter == "image" ? ChipToneName.Ink : ChipToneName.Outline;
        FilterText.Tone = filter == "text" ? ChipToneName.Ink : ChipToneName.Outline;
        RebuildFiltered();
    }

    private void RebuildFiltered()
    {
        _dirty = false;
        _matchedAll.Clear();
        foreach (var item in ViewModel.Items)
        {
            if (MatchesFilter(item))
                _matchedAll.Add(item);
        }

        FilteredItems.Clear();
        var initial = Math.Min(PageSize, _matchedAll.Count);
        for (var i = 0; i < initial; i++)
            FilteredItems.Add(_matchedAll[i]);

        UpdateFooter();
    }

    private void AppendNextPage()
    {
        if (_loadingMore || FilteredItems.Count >= _matchedAll.Count) return;
        _loadingMore = true;
        try
        {
            var start = FilteredItems.Count;
            var end = Math.Min(_matchedAll.Count, start + PageSize);
            for (var i = start; i < end; i++)
                FilteredItems.Add(_matchedAll[i]);
            UpdateFooter();
        }
        finally
        {
            _loadingMore = false;
        }
    }

    private void UpdateFooter()
    {
        if (LoadMoreBtn is null) return;
        var remaining = _matchedAll.Count - FilteredItems.Count;
        if (remaining > 0)
        {
            LoadMoreText.Text = $"加载更多历史（剩余 {remaining} 条）";
            LoadMoreBtn.Visibility = Visibility.Visible;
        }
        else
        {
            LoadMoreBtn.Visibility = Visibility.Collapsed;
        }
    }

    private void OnLoadMoreClick(object sender, RoutedEventArgs e) => AppendNextPage();

    private void OnFilterAllTapped(object sender, TappedRoutedEventArgs e) => SetFilter("all");
    private void OnFilterFileTapped(object sender, TappedRoutedEventArgs e) => SetFilter("file");
    private void OnFilterImageTapped(object sender, TappedRoutedEventArgs e) => SetFilter("image");
    private void OnFilterTextTapped(object sender, TappedRoutedEventArgs e) => SetFilter("text");

    private void OnClipboardCopyClick(object sender, RoutedEventArgs e)
    {
        if (sender is not FrameworkElement fe || fe.DataContext is not MockClipboard item) return;
        var dp = new DataPackage();
        dp.SetText(item.Body ?? "");
        Clipboard.SetContent(dp);
    }
}
