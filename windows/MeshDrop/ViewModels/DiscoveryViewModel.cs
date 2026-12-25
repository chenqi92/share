using System.Collections.ObjectModel;
using System.Linq;
using CommunityToolkit.Mvvm.ComponentModel;
using MeshDrop.Mock;
using MeshDrop.Transport;
using Microsoft.UI.Xaml;

namespace MeshDrop.ViewModels;

public sealed partial class DiscoveryViewModel : ObservableObject
{
    private readonly ShareEngine _engine = ShareEngine.Shared;

    public ObservableCollection<MockDevice> Devices { get; }
    public ObservableCollection<string> VpnPeers => _engine.VpnPeers;

    [ObservableProperty] private string _selectedId = "";
    [ObservableProperty] private bool _isScanning;
    [ObservableProperty] private string? _lastError;
    [ObservableProperty] private string _newVpnPeer = "";

    public MockDevice? Selected => Devices.FirstOrDefault(d => d.Id == SelectedId);

    // 仅在存在在线设备时展示右侧详情与拖拽栏；0 台设备时收起右侧空白框，让雷达舞台居中舒展。
    public Visibility HasDevicesVisibility =>
        Devices.Count > 0 ? Visibility.Visible : Visibility.Collapsed;
    public Visibility DetailVisibility =>
        Selected is not null ? Visibility.Visible : Visibility.Collapsed;
    public Visibility EmptyDetailVisibility =>
        (Devices.Count > 0 && Selected is null) ? Visibility.Visible : Visibility.Collapsed;

    public string PeerCountText => I18n.T("discovery.peerCountFormat", Devices.Count);

    public bool IsEmpty => Devices.Count == 0 && !IsScanning;

    public DiscoveryViewModel()
    {
        Devices = new ProjectedCollection<MeshDrop.Models.Device, MockDevice>(
            _engine.Devices, d => d.ToMock());
        Devices.CollectionChanged += (_, _) =>
        {
            if (Selected is null)
                SelectedId = Devices.FirstOrDefault()?.Id ?? "";

            OnPropertyChanged(nameof(PeerCountText));
            OnPropertyChanged(nameof(HasDevicesVisibility));
            OnPropertyChanged(nameof(Selected));
            OnPropertyChanged(nameof(DetailVisibility));
            OnPropertyChanged(nameof(EmptyDetailVisibility));
            OnPropertyChanged(nameof(IsEmpty));
        };

        SelectedId = Devices.FirstOrDefault()?.Id ?? "";
        IsScanning = _engine.IsStarting;
        LastError = _engine.LastError;
        _engine.PropertyChanged += OnEnginePropertyChanged;
    }

    private void OnEnginePropertyChanged(object? sender, System.ComponentModel.PropertyChangedEventArgs e)
    {
        switch (e.PropertyName)
        {
            case nameof(ShareEngine.IsStarting):
                IsScanning = _engine.IsStarting;
                OnPropertyChanged(nameof(IsEmpty));
                break;
            case nameof(ShareEngine.LastError):
                LastError = _engine.LastError;
                break;
        }
    }

    partial void OnSelectedIdChanged(string value)
    {
        OnPropertyChanged(nameof(Selected));
        OnPropertyChanged(nameof(DetailVisibility));
        OnPropertyChanged(nameof(EmptyDetailVisibility));
    }

    public void AddVpnPeerFromInput()
    {
        var raw = (NewVpnPeer ?? "").Trim();
        if (raw.Length == 0) return;
        _engine.AddVpnPeer(raw);
        NewVpnPeer = "";
    }

    public void RemoveVpnPeer(string addr)
    {
        _engine.RemoveVpnPeer(addr);
    }
}
