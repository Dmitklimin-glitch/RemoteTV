import Foundation
import Network

enum NetworkFactory {
    // TLS без проверки сервера (сертификат ТВ самоподписанный),
    // с нашим клиентским сертификатом (mutual TLS)
    static func tlsParameters() -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let opts = tls.securityProtocolOptions

        if let identity = TVIdentity.shared.makeIdentity(),
           let secIdentity = sec_identity_create(identity) {
            sec_protocol_options_set_local_identity(opts, secIdentity)
        }

        sec_protocol_options_set_verify_block(opts, { metadata, _, complete in
            // Достаём сертификат сервера (ТВ) — нужны modulus/exponent
            if let trust = sec_protocol_metadata_get_server_certs(metadata),
               SecTrustGetCertificateCount(trust) > 0,
               let leaf = SecTrustGetCertificateAtIndex(trust, 0) {
                let der = SecCertificateCopyData(leaf) as Data
                if let keys = DERParser.rsaKeys(fromX509: der) {
                    DispatchQueue.main.async {
                        Pairing.sharedServerKeys = keys
                    }
                }
            }
            complete(true)
        }, DispatchQueue.global())

        let params = NWParameters(tls: tls)
        return params
    }
}
