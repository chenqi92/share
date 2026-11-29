using System.Collections.ObjectModel;
using MeshDrop.Mock;
using MeshDrop.ViewModels;
using MeshDrop.Views.Controls;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Input;
using Windows.ApplicationModel.DataTransfer;

namespace MeshDrop.Views.Pages;

public sealed partial class HistoryPage : Microsoft.UI.Xaml.Controls.UserControl
{
    public HistoryViewModel ViewModel { get; }
    public ObservableCollection<MockHistory> FilteredItems { get; } = new();

    private string _activeFilter = "all";

    public HistoryPage()
    {
        ViewModel = new HistoryViewModel();
        InitializeComponent();

        FilterAll.Text = I18n.T("history.filterAll.Text");
        FilterFile.Text = I18n.T("history.filterFile.Text");
        FilterImage.Text = I18n.T("history.filterImage.Text");
        FilterText.Text = I18n.T("history.filterText.Text");

        ViewModel.Items.CollectionChanged += (_, _) => RebuildFiltered();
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
        FilteredItems.Clear();
        foreach (var item in ViewModel.Items)
        {
            var match = _activeFilter switch
            {
                "file" => item.Kind == MockHistoryKind.File && !FileActions.IsImage(item.Ext ?? item.LocalPath),
                "image" => item.Kind == MockHistoryKind.Image || (item.Kind == MockHistoryKind.File && FileActions.IsImage(item.Ext ?? item.LocalPath)),
                "text" => item.Kind == MockHistoryKind.Text,
                _ => true,
            };
            if (match) FilteredItems.Add(item);
        }
    }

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
