using System;
using System.Collections.ObjectModel;
using System.Collections.Specialized;
using MeshDrop.Mock;
using MeshDrop.Transport;
using MeshDrop.ViewModels;
using MeshDrop.Views.Controls;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Input;

namespace MeshDrop.Views.Pages;

public sealed partial class TransfersPage : Microsoft.UI.Xaml.Controls.UserControl
{
    public TransfersViewModel ViewModel { get; }
    public ObservableCollection<MockTransfer> FilteredItems { get; } = new();

    private string _activeFilter = "all";
    private bool _dirty = true;

    public TransfersPage()
    {
        ViewModel = new TransfersViewModel();
        InitializeComponent();

        FilterAll.Text = I18n.T("transfers.filterAll.Text");
        FilterActive.Text = I18n.T("transfers.filterActive.Text");
        FilterDone.Text = I18n.T("transfers.filterDone.Text");
        SessionTile.Label = I18n.T("transfers.tileSession");
        UpTile.Label = I18n.T("transfers.tileUp");
        DownTile.Label = I18n.T("transfers.tileDown");
        TasksDivider.Label = I18n.T("transfers.tasksDivider");

        ViewModel.All.CollectionChanged += OnAllCollectionChanged;
        Loaded += (_, _) =>
        {
            if (Visibility == Visibility.Visible && _dirty)
                RebuildFiltered();
        };
        RegisterPropertyChangedCallback(VisibilityProperty, (_, _) =>
        {
            if (Visibility == Visibility.Visible && _dirty)
                RebuildFiltered();
        });
    }

    private bool MatchesFilter(MockTransfer item) => _activeFilter switch
    {
        "active" => item.State is MockTransferState.Sending or MockTransferState.Receiving or MockTransferState.Queued,
        "done" => item.State is MockTransferState.Done,
        _ => true,
    };

    private void OnAllCollectionChanged(object? sender, NotifyCollectionChangedEventArgs e)
    {
        if (Visibility != Visibility.Visible)
        {
            _dirty = true;
            return;
        }

        switch (e.Action)
        {
            case NotifyCollectionChangedAction.Add when e.NewItems is not null:
            {
                var top = e.NewStartingIndex == 0;
                foreach (MockTransfer added in e.NewItems)
                {
                    if (!MatchesFilter(added)) continue;
                    if (top) FilteredItems.Insert(0, added);
                    else FilteredItems.Add(added);
                }
                return;
            }
            case NotifyCollectionChangedAction.Replace when e.NewItems is not null:
            {
                foreach (MockTransfer updated in e.NewItems)
                {
                    var matches = MatchesFilter(updated);
                    var idx = -1;
                    for (var i = 0; i < FilteredItems.Count; i++)
                    {
                        if (string.Equals(FilteredItems[i].Id, updated.Id, StringComparison.Ordinal))
                        {
                            idx = i;
                            break;
                        }
                    }
                    if (idx >= 0)
                    {
                        if (matches) FilteredItems[idx] = updated;
                        else FilteredItems.RemoveAt(idx);
                    }
                    else if (matches)
                    {
                        RebuildFiltered();
                        return;
                    }
                }
                return;
            }
            case NotifyCollectionChangedAction.Remove when e.OldItems is not null:
            {
                foreach (MockTransfer removed in e.OldItems)
                {
                    for (var i = FilteredItems.Count - 1; i >= 0; i--)
                    {
                        if (string.Equals(FilteredItems[i].Id, removed.Id, StringComparison.Ordinal))
                        {
                            FilteredItems.RemoveAt(i);
                            break;
                        }
                    }
                }
                return;
            }
        }

        RebuildFiltered();
    }

    private void SetFilter(string filter)
    {
        _activeFilter = filter;
        ViewModel.Filter = filter;
        FilterAll.Tone = filter == "all" ? ChipToneName.Ink : ChipToneName.Outline;
        FilterActive.Tone = filter == "active" ? ChipToneName.Ink : ChipToneName.Outline;
        FilterDone.Tone = filter == "done" ? ChipToneName.Ink : ChipToneName.Outline;
        RebuildFiltered();
    }

    private void RebuildFiltered()
    {
        _dirty = false;
        FilteredItems.Clear();
        foreach (var item in ViewModel.All)
        {
            if (MatchesFilter(item))
                FilteredItems.Add(item);
        }
    }

    private void OnFilterAllTapped(object sender, TappedRoutedEventArgs e) => SetFilter("all");
    private void OnFilterActiveTapped(object sender, TappedRoutedEventArgs e) => SetFilter("active");
    private void OnFilterDoneTapped(object sender, TappedRoutedEventArgs e) => SetFilter("done");

    private void OnRowCancelRequested(object sender, EventArgs e)
    {
        if (sender is TransferRowControl row && row.Tag is MockTransfer item)
        {
            ViewModel.CancelCommand.Execute(item);
        }
    }

    private void OnAcceptFile(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: Guid id })
            ShareEngine.Shared.RespondToFileOffer(id, true);
    }

    private void OnRejectFile(object sender, RoutedEventArgs e)
    {
        if (sender is FrameworkElement { Tag: Guid id })
            ShareEngine.Shared.RespondToFileOffer(id, false);
    }
}
