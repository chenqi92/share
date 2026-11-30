using System;
using System.Collections.Concurrent;
using System.Collections.Generic;
using System.IO;
using System.Security.Cryptography;
using System.Security.Cryptography.X509Certificates;
using Org.BouncyCastle.Crypto;
using Org.BouncyCastle.Security;
using Org.BouncyCastle.Tls;
using Org.BouncyCastle.Tls.Crypto;
using Org.BouncyCastle.Tls.Crypto.Impl.BC;
using Certificate = Org.BouncyCastle.Tls.Certificate;

namespace MeshDrop.Gateway;

// Browser HTTPS uses the existing gateway certificate and pairing-code auth.
// Managed TLS keeps TLS 1.3 available on Windows 10; HTTP/2 is not implemented.
internal sealed class GatewayTls : IDisposable
{
    // 证书私钥只在首次握手时导出一次，后续连接复用（按指纹缓存）。
    private static readonly ConcurrentDictionary<string, AsymmetricKeyParameter> s_keys = new();

    private readonly TlsServerProtocol _protocol;

    internal GatewayTls(Stream network) => _protocol = new TlsServerProtocol(network);

    internal Stream Authenticate(X509Certificate2 certificate)
    {
        _protocol.Accept(new Server(certificate));
        return new MeshDrop.Transport.DuplexTlsStream(_protocol.Stream);
    }

    public void Dispose() { try { _protocol.Close(); } catch { } }

    /// <summary>
    /// 证书存储中持久化的 CNG 私钥导出策略通常只有 AllowExport（无 AllowPlaintextExport），
    /// .NET 8 上直接 ExportPkcs8PrivateKey 会抛「不支持请求的操作」，导致每次握手都回 internal_error。
    /// CNG 允许以口令加密形式导出，因此先加密导出、再导入临时密钥后取明文 PKCS#8。
    /// </summary>
    internal static byte[] ExportPkcs8(RSA key)
    {
        try
        {
            return key.ExportPkcs8PrivateKey();
        }
        catch (CryptographicException)
        {
            var password = Convert.ToHexString(RandomNumberGenerator.GetBytes(24)).ToCharArray();
            try
            {
                var pbe = new PbeParameters(PbeEncryptionAlgorithm.Aes256Cbc, HashAlgorithmName.SHA256, 2048);
                var encrypted = key.ExportEncryptedPkcs8PrivateKey(password, pbe);
                using var temp = RSA.Create();
                temp.ImportEncryptedPkcs8PrivateKey(password, encrypted, out _);
                return temp.ExportPkcs8PrivateKey();
            }
            finally
            {
                Array.Clear(password);
            }
        }
    }

    private static AsymmetricKeyParameter PrivateKeyFor(X509Certificate2 certificate) =>
        s_keys.GetOrAdd(certificate.Thumbprint, _ =>
        {
            using var key = certificate.GetRSAPrivateKey() ?? throw new CryptographicException("Missing gateway RSA key.");
            var pkcs8 = ExportPkcs8(key);
            try { return PrivateKeyFactory.CreateKey(pkcs8); }
            finally { CryptographicOperations.ZeroMemory(pkcs8); }
        });

    private sealed class Server(X509Certificate2 certificate) : DefaultTlsServer(new BcTlsCrypto(new SecureRandom()))
    {
        protected override ProtocolVersion[] GetSupportedVersions() => new[] { ProtocolVersion.TLSv13 };
        protected override int[] GetSupportedCipherSuites() => new[]
        {
            CipherSuite.TLS_AES_256_GCM_SHA384, CipherSuite.TLS_CHACHA20_POLY1305_SHA256,
            CipherSuite.TLS_AES_128_GCM_SHA256
        };
        protected override IList<ProtocolName> GetProtocolNames() => new[] { ProtocolName.AsUtf8Encoding("http/1.1") };
        public override TlsCredentials GetCredentials()
        {
            var crypto = (BcTlsCrypto)Crypto;
            return new BcDefaultTlsCredentialedSigner(new TlsCryptoParameters(m_context), crypto,
                PrivateKeyFor(certificate),
                new Certificate(Array.Empty<byte>(), new[] { new CertificateEntry(crypto.CreateCertificate(certificate.RawData), null) }),
                SignatureAndHashAlgorithm.rsa_pss_rsae_sha256);
        }
    }
}
