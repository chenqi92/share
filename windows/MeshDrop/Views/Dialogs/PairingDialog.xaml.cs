using MeshDrop.Models;
using MeshDrop.ViewModels;
using Microsoft.UI.Xaml.Controls;

namespace MeshDrop.Views.Dialogs;

public sealed partial class PairingDialog : ContentDialog
{
    public PairingDecision? Decision { get; private set; }

    public PairingDialog(PendingPairingVM pairing)
    {
        InitializeComponent();
        PeerLine.Text = $"{pairing.Who} · {pairing.DeviceName}";
        FingerprintText.Text = pairing.Fingerprint;
    }

    private void OnTrust(object sender, Microsoft.UI.Xaml.RoutedEventArgs e)
    {
        Decision = PairingDecision.Trust;
        Hide();
    }

    private void OnAllowOnce(object sender, Microsoft.UI.Xaml.RoutedEventArgs e)
    {
        Decision = PairingDecision.AllowOnce;
        Hide();
    }

    private void OnReject(object sender, Microsoft.UI.Xaml.RoutedEventArgs e)
    {
        Decision = PairingDecision.Reject;
        Hide();
    }
}
