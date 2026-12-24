// SPDX-License-Identifier: AGPL-3.0-only

using CouchSubs.Core;

namespace CouchSubs.Shell;

/// <summary>
/// Ana ekranın "çeviri yok" uyarısı ne zaman gösterilir (Mac CouchSubsCore/TranslatorGap ile aynı kural). Ücretsiz motor bu
/// bilgisayarda açılamıyorken satırlar oyun paketinden geliyorsa uyarı yanlıştır: paketle oynayan kullanıcı onu sürekli
/// görüyordu. Uyarı ancak art arda <see cref="Limit"/> satır çevrilemeyince çıkar, çevrilen ilk satırda kalkar. İndirilmemiş
/// model (<see cref="TranslatorStatus.NeedsDownload"/>) tek adımla düzeldiği için hemen söylenir.
/// </summary>
public sealed class TranslatorGap
{
    public const int Limit = 3;

    /// <summary>Çevrilen son satırdan beri motorun çeviremediği satırlar.</summary>
    public int Missed { get; private set; }

    /// <summary>Yeni oturum ya da çevrilen satır (paketten ya da motordan).</summary>
    public void Reset() => Missed = 0;

    /// <summary>Motor satırı çeviremedi.</summary>
    public void LineFailed() => Missed++;

    /// <param name="packOnly">"Yalnızca Oyun Paketi" etkili, motora hiç gidilmez.</param>
    /// <param name="usesPacks">Satırlar oyun paketlerinde aranıyor.</param>
    public bool NeedsWarning(TranslatorStatus status, bool packOnly, bool usesPacks) => status switch
    {
        TranslatorStatus.Ready => false,
        TranslatorStatus.NeedsDownload => !packOnly,
        _ => !packOnly && (!usesPacks || Missed >= Limit),
    };

    /// <summary>
    /// Bir satırın sonucundan sonra motorun durumu. Çevrimiçi motor açıkken satır yalnız o çeviremeyince ücretsiz yedeğe
    /// düşer; yedeğin bu bilgisayarda açılamaması asıl sorun değildir ve "Gemini ya da DeepL'i seçin" uyarısı motorun gerçek
    /// hatasını gizlerdi (Mac TranslatorStatus.after, GitHub #1322). Eksik model yine söylenir: indirilirse yedek çalışır.
    /// </summary>
    public static TranslatorStatus After(TranslatorStatus? error, bool onlineActive) => error switch
    {
        null => TranslatorStatus.Ready,
        TranslatorStatus.EngineFailed or TranslatorStatus.Unsupported when onlineActive => TranslatorStatus.Ready,
        { } status => status,
    };
}
