// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Otomatik ekran yazısının türleri; Ayarlar'da her biri ayrı açılıp kapanır (kullanıcı isteği, X: "telefon, eylemler
/// çevirisini kullanmak istiyorum, menülerde olmasını istemiyorum"). Sıra ve adlar dört platformda aynıdır (Windows:
/// ScreenTextKind.cs, Android: ScreenTextKind.kt). "Ekranı çevir" (elle) türlerden etkilenmez, her şeyi çevirir.
public enum ScreenTextKind: String, CaseIterable, Sendable {
    /// GTA 6 telefonu (telefon okuyucusu) ve hazır mesaj kartı alanı.
    case phone
    /// Görev ve hedef yazısı (altyazıdan ayrılan görev satırı, `MissionLine`) ve haritada basılan görevin/konumun bilgi
    /// kartı (`MissionCard`; menüde açılsa da bu türdendir, ayrı anahtarı yoktur).
    case mission
    /// Yardım ve ipucu kutuları, eylemler: tuş ipuçları, etkileşim istemleri; hazır yardım kutusu alanı.
    case help
    /// Menüler (duraklatma, harita, ayarlar): dedektörün menü durumunda bulduğu alanlar.
    case menu
    /// Diğer ekran yazıları (kısa başlık, yer adı, bildirim).
    case other

    /// Alanın türü yerinden belli mi: hazır alanlar, görev satırı ve menü alanları. Kullanıcının kendi ek alanı nil
    /// (her zaman okunur); menü dışındaki otomatik alanın türü okunan yazıdan çıkar (`of(paragraphs:)`).
    public static func of(_ area: ExtraArea) -> ScreenTextKind? {
        switch area.id {
        case GameAreaPresets.phoneId: return .phone
        case GameAreaPresets.helpId: return .help
        case MissionLine.areaId: return .mission
        default: return area.auto && area.menu ? .menu : nil
        }
    }

    /// Pas turunda alan okunur mu: türü açık ya da yerinden belli değil. Menüler kapalıyken de kart boyundaki menü alanı
    /// (en çok `MissionCard.maxWidth` genişlik, ekranın yarısı yükseklik) "Görev ve hedef yazısı" açıksa okunur: haritada
    /// açılan görev kartı menü sayılan ekranda durur; kart değilse çizilmez (bkz. `RegionWatcher.kind`).
    public static func reads(_ area: ExtraArea, allows: (ScreenTextKind) -> Bool) -> Bool {
        guard let kind = of(area) else { return true }
        if allows(kind) { return true }
        let region = area.region
        return kind == .menu && allows(.mission)
            && region.right - region.left <= MissionCard.maxWidth && region.bottom - region.top <= 0.5
    }

    /// Kısa etiketten uzun sayılan yazı (yardım kutusu cümlesi) en az bu kadar sözcük.
    static let helpWords = 8

    /// Menü dışındaki otomatik alanın türü: tuş simgesi ya da tuş ipucu ("Press ✕ to jump", "R2 Aim") taşıyan, birden çok
    /// parçalı ya da uzun (en az `helpWords` sözcük) yazı yardım/eylemdir; noktalamayla biten kısa tek cümle ("Follow Paulie
    /// to the car.") ve görev fiiliyle başlayan noktalamasız hedef ("Get in the van", `isObjective`) görev/hedeftir; kısa
    /// başlık (yer adı) diğerdir.
    public static func of(paragraphs: [String]) -> ScreenTextKind { of(paragraphs: paragraphs, objectives: true) }

    /// `objectives`: noktalamasız görev hedefi (`isObjective`) görev sayılır. Menü durumundaki alanın HUD denetimi (`isHud`)
    /// saymaz: menü satırı da fiille başlayabilir ("Return to Game").
    static func of(paragraphs: [String], objectives: Bool) -> ScreenTextKind {
        if paragraphs.contains(where: { $0.contains(ButtonIcons.marker) || ButtonPrompts.isPrompt(IconText.plain($0)) }) {
            return .help
        }
        let words = paragraphs.reduce(0) { $0 + IconText.plain($1).split(whereSeparator: \.isWhitespace).count }
        if paragraphs.count >= 2 || words >= helpWords { return .help }
        // Noktalamayla biten kısa tek cümle görev/hedef yazısıdır ("Follow Paulie to the car."), başlık değil.
        let last = IconText.plain(paragraphs.first ?? "").trimmingCharacters(in: CharacterSet(charactersIn: " \"'\u{201D}\u{2019}"))
        if words >= 2 && paragraphs.count == 1 && last.last.map({ ".!?".contains($0) }) == true { return .mission }
        return objectives && paragraphs.count == 1 && isObjective(paragraphs[0]) ? .mission : .other
    }

    /// Görev hedefini açan fiiller (GTA 6: "Get in the van", "Retrieve the cash bag", "Enter the smoke", "Follow Boot").
    /// Dört platformda aynı liste; ortak deneme dosyası Fixtures/map-card-kind.json ("objectiveVerbs").
    public static let objectiveVerbs: Set<String> = [
        "approach", "board", "break", "bring", "catch", "chase", "check", "climb", "collect", "defend", "deliver", "destroy",
        "drive", "eliminate", "enter", "escape", "evade", "exit", "find", "follow", "get", "go", "grab", "head", "help",
        "hide", "inspect", "investigate", "kill", "leave", "locate", "lose", "meet", "open", "park", "pick", "protect",
        "pursue", "reach", "rescue", "retrieve", "return", "search", "shoot", "speak", "steal", "survive", "tail", "take",
        "talk", "track", "wait",
    ]

    /// GPS yön sözcükleri: "Head Left", "Go Straight" görev değildir ("Turn", "Keep" listede yok).
    static let directionWords: Set<String> = ["left", "right", "ahead", "around", "straight", "back", "u-turn"]

    /// Noktalamasız görev hedefi (CS-J2BUG2, Android beta.126, GTA 6 Bölüm 3): büyük harfle başlayan, küçük harf taşıyan,
    /// en az iki, `helpWords`'ten az sözcüklü, görev fiiliyle (`objectiveVerbs`) başlayan tek satır. GTA 6 hedefleri nokta
    /// koymuyor; "diğer" sayılıp kullanıcıda Diğer kapalıyken "kapalı tür (OTHER)" ile atılıyordu. GPS yönleri ("Keep
    /// Left", "Turn Right"), bildirimler ("Map updated", "Workout complete"), iki nokta taşıyan satır ve tuş ipucu sayılmaz.
    /// Windows (ScreenTextKinds.IsObjective) ve Android (isObjective) aynı.
    public static func isObjective(_ text: String) -> Bool {
        if text.contains(ButtonIcons.marker) || ButtonPrompts.isPrompt(IconText.plain(text)) { return false }
        let plain = IconText.plain(text).trimmingCharacters(in: CharacterSet(charactersIn: " \"'\u{201C}\u{201D}\u{2018}\u{2019}"))
        let words = plain.split(whereSeparator: \.isWhitespace).map { String($0).lowercased() }
        guard (2..<helpWords).contains(words.count), !plain.contains(":"), plain.first?.isUppercase == true,
              plain.contains(where: \.isLowercase), objectiveVerbs.contains(words[0]) else { return false }
        return !words.dropFirst().allSatisfy { directionWords.contains($0) }
    }

    /// Haritanın görev kartı sütunu (karede oran): GTA 6 haritasında kart sağ ortada durur (başlık x≈0,55-0,58, açıklama
    /// satırları x 0,548-0,80, y 0,36-0,60; CS-8H8GWC kart izleri). Sekmeler (üstte) ve tuş çubuğu (altta) dışında kalır.
    static let cardLeft = 0.48
    static let cardRight = 0.84
    static let cardTop = 0.33
    static let cardBottom = 0.68

    /// Harita açıkken kartın sütununda okunan düz yazı kartın açıklamasıdır (CS-8H8GWC, Android beta.126 realme, GTA 6;
    /// "Tuş ipuçlarını da çevir" kapalı): kartın başlığı okumaya girmeyince `MissionCard` tanınmıyor, açıklama ("A damaged
    /// van pulled into this…", "help delivering product for c…", "All key valuables found…") yalnız uzunluğu ya da parça
    /// sayısı yüzünden `of(paragraphs:)`'ta yardım sayılıp "kapalı tür (HELP)" ile atılıyordu; ayarın notu "görev kartları
    /// çevrilir" diyor. Tuş simgeli/tuş ipuçlu ya da tuş çubuğu satırı, küçük harfsiz yazı (sekmeler "JASON & LUCIA MAP
    /// BRIEF", tuş çubuğu) ve sütun dışındaki yazı sayılmaz. Windows (IsMapCardText) ve Android (isMapCardText) aynı; ortak
    /// deneme dosyası Fixtures/map-card-kind.json.
    public static func isMapCardText(_ paragraphs: [String], box: TextBox?) -> Bool {
        guard let box, !paragraphs.isEmpty else { return false }
        if box.left < cardLeft || box.right > cardRight || box.top < cardTop || box.bottom > cardBottom { return false }
        if paragraphs.contains(where: {
            $0.contains(ButtonIcons.marker) || ButtonPrompts.isPrompt(IconText.plain($0)) || isButtonBarLine($0)
        }) { return false }
        return paragraphs.contains { IconText.plain($0).contains(where: \.isLowercase) }
    }

    /// Menü dışındaki otomatik alanın türü, harita açıkken (`map`): `of(paragraphs:)` yalnız uzunluk ya da parça sayısı
    /// yüzünden yardım dediyse ve yazı kartın açıklamasıysa (`isMapCardText`) görevdir. Harita dışında `of(paragraphs:)`.
    public static func of(paragraphs: [String], box: TextBox?, map: Bool) -> ScreenTextKind {
        let kind = of(paragraphs: paragraphs)
        return map && kind == .help && isMapCardText(paragraphs, box: box) ? .mission : kind
    }

    /// Tuş çubuğu satırı (#1662: Görev ve İpuçları › "Tuş ipuçlarını da çevir" kapalıyken çevrilmez): tuş simgeli ya da
    /// tuş ipucu kalıbında satır ("RECENTER L3", "R3", "Press ✕ to jump"; `ButtonPrompts.isPrompt`, `isBarPiece`) ya da
    /// simgesi okunmamış BÜYÜK HARFLİ tuş çubuğu komutu ("ADD MARKER", "SET DESTINATION X", "EXIT ("; `UiCommands.translateCommand`).
    /// Küçük harfli kısa yazı (telefon mesajı "Exit") komut sayılmaz. Windows (ScreenTextKinds.IsButtonBarLine) ve Android aynı.
    public static func isButtonBarLine(_ text: String) -> Bool {
        if text.contains(ButtonIcons.marker) { return true }
        let plain = IconText.plain(text).trimmingCharacters(in: .whitespaces)
        guard !plain.isEmpty else { return false }
        if ButtonPrompts.isPrompt(plain) || ButtonPrompts.isBarPiece(plain) { return true }
        return plain.contains(where: \.isLetter) && plain == plain.uppercased() && UiCommands.translateCommand(plain) != nil
    }

    /// Okumadan tuş çubuğu satırları (`isButtonBarLine`) atılır: "Tuş ipuçlarını da çevir" kapalıyken hazır alanda (GTA 6
    /// haritasında mesaj alanı sağ alttaki tuş çubuğunu da okuyor) ve menü dışındaki otomatik alanda (görev kartıyla aynı
    /// okumaya düşen tuş satırı). Menü alanına uygulanmaz: oradaki tuş satırı alanı menü bileşeni olmaktan çıkarır
    /// (`isHud`, #1240). Hiçbir satır atılmazsa aynı okuma döner.
    public static func withoutButtonBar(_ reading: Reading) -> Reading {
        let kept = reading.lines.filter { !isButtonBarLine($0.text) }
        return kept.count == reading.lines.count ? reading : Reading(lines: kept)
    }

    /// Hazır mesaj alanı (sağ alt, y 0,45-0,98) haritanın tuş çubuğunu okudu mu (#1717, beta.125 Windows + Xbox, CS-YE6CTV):
    /// harita açıkken bu alanın okuması hiç çizilmez. #1738 alanı y 0,98'e uzatınca tuş çubuğunu ("RECENTER … EXIT") da
    /// okuyordu; yazı tanıma çubuğu üstündeki yer adlarıyla ("STREETWEAR", "Bayside", kartın "DONKS" etiketi) tek blokta
    /// birleştiriyor, Türkçe örtüler iki kat boyda (5,6-6,3) çizilip komşu tuşları ve haritayı kapatıyordu. #1762'deki
    /// "tuş çubuğu otomatik alanda okunsun" kuralı yalnız o turda otomatik alan önerildiyse işliyordu. Artık tuş çubuğu yalnız
    /// otomatik alandan gelir; o tur otomatik alan önerilmediyse tuş çubuğu o tur çizilmez. Windows ve Android aynı.
    public static func dropsMapBar(_ area: ExtraArea, lines: [String]) -> Bool {
        area.id == GameAreaPresets.phoneId && UiCommands.mentionsMapBar(lines)
    }

    /// Bu alanın okumasından tuş çubuğu atılır mı (`withoutButtonBar`): yardım türü kapalı, alan hazır alan ya da menü dışı
    /// otomatik alan.
    public static func dropsButtonBar(_ area: ExtraArea, allows: (ScreenTextKind) -> Bool) -> Bool {
        !allows(.help) && (GameAreaPresets.isPreset(area.id) || (area.auto && !area.menu))
    }

    /// Menü durumundaki alanın yazısı tuş ipucu ya da görev/HUD yazısı: bütün parçaları tuş ipucu ya da tuş simgeli, ya da
    /// noktalamayla biten kısa tek cümle (`.mission`). Böyle alan menü bileşeni sayılmaz (`ScreenTextDetector.markHud`,
    /// #1240; Windows ve Android ile aynı).
    public static func isHud(_ paragraphs: [String]) -> Bool {
        guard !paragraphs.isEmpty else { return false }
        return paragraphs.allSatisfy { $0.contains(ButtonIcons.marker) || ButtonPrompts.isPrompt(IconText.plain($0)) }
            || of(paragraphs: paragraphs, objectives: false) == .mission
    }
}

extension UserSettings {
    /// Bu tür ekran yazısı çevrilir mi. "Ekran yazılarını otomatik çevir" kapalıyken türler uygulanmaz (hazır alanlar ve
    /// telefon kendi ayarlarıyla eskisi gibi çalışır).
    public func screenTextAllows(_ kind: ScreenTextKind) -> Bool {
        guard autoScreenText else { return true }
        switch kind {
        case .phone: return screenTextPhone
        case .mission: return screenTextMission
        case .help: return screenTextHelp
        case .menu: return screenTextMenus
        case .other: return screenTextOther
        }
    }

    /// GTA 6 telefonu okunur mu: kendi ayarı ("GTA 6 telefonunu otomatik çevir") ya da otomatik ekran yazısında Telefon
    /// türü açık.
    public var readsGamePhone: Bool { autoReadGamePhone || (autoScreenText && screenTextPhone) }

    /// Ayarlardaki tek "GTA 6 Telefonunu Çevir" anahtarı (dört platformda aynı). Eskiden aynı işi yapan iki anahtar vardı
    /// ("GTA 6 telefonunu otomatik çevir" ve otomatik ekran yazısında "Telefon" türü); ikisi birlikte yazılır, kayıt
    /// anahtarları değişmez. Okunan değer `readsGamePhone`'dur: iki alan eşitken onların değeri.
    public var translatesGamePhone: Bool {
        get { readsGamePhone }
        set {
            autoReadGamePhone = newValue
            screenTextPhone = newValue
        }
    }

    /// İki eski telefon anahtarını birleştirir (göç; her açılışta güvenle çalışır): ikisi farklıysa telefonun o an gerçekten
    /// okunup okunmadığı (`readsGamePhone`) ikisine de yazılır, böylece kullanıcının açık seçimi korunur. Dönüş: değişti.
    @discardableResult
    public mutating func mergingGamePhoneSwitches() -> Bool {
        guard autoReadGamePhone != screenTextPhone else { return false }
        translatesGamePhone = readsGamePhone
        return true
    }
}
