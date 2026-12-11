// SPDX-License-Identifier: AGPL-3.0-only

package com.couchsubs.mobile.core

/**
 * Otomatik ekran yazısının türleri; Ayarlar'da her biri ayrı açılıp kapanır (kullanıcı isteği, X: "telefon, eylemler
 * çevirisini kullanmak istiyorum, menülerde olmasını istemiyorum"). Sıra ve adlar dört platformda aynıdır (Mac/iPhone:
 * ScreenTextKind.swift, Windows: ScreenTextKind.cs). "Ekranı çevir" (elle) türlerden etkilenmez, her şeyi çevirir.
 */
enum class ScreenTextKind {
    /** GTA 6 telefonu (telefon okuyucusu) ve hazır mesaj kartı alanı. */
    PHONE,
    /**
     * Görev ve hedef yazısı (altyazıdan ayrılan görev satırı, [MissionLine]) ve haritada basılan görevin/konumun bilgi
     * kartı ([MissionCard]; menüde açılsa da bu türdendir, ayrı anahtarı yoktur).
     */
    MISSION,
    /** Yardım ve ipucu kutuları, eylemler: tuş ipuçları, etkileşim istemleri; hazır yardım kutusu alanı. */
    HELP,
    /** Menüler (duraklatma, harita, ayarlar): bulucunun menü durumunda bulduğu alanlar. */
    MENU,
    /** Diğer ekran yazıları (kısa başlık, yer adı, bildirim). */
    OTHER;

    companion object {
        /**
         * Pas turunda alan okunur mu: türü açık ya da yerinden belli değil. Menüler kapalıyken de kart boyundaki menü
         * alanı (en çok [MissionCard.MAX_WIDTH] genişlik, ekranın yarısı yükseklik) "Görev ve hedef yazısı" açıksa okunur:
         * haritada açılan görev kartı menü sayılan ekranda durur; kart değilse çizilmez (bkz. [RegionWatcher.kind]).
         */
        fun reads(area: ExtraArea, allows: (ScreenTextKind) -> Boolean): Boolean {
            val kind = of(area) ?: return true
            if (allows(kind)) return true
            val region = area.region
            return kind == MENU && allows(MISSION) &&
                region.right - region.left <= MissionCard.MAX_WIDTH && region.bottom - region.top <= 0.5
        }

        /** Kısa etiketten uzun sayılan yazı (yardım kutusu cümlesi) en az bu kadar sözcük. */
        const val HELP_WORDS = 8

        /**
         * Alanın türü yerinden belli mi: hazır alanlar, görev satırı ve menü alanları. Kullanıcının kendi ek alanı null
         * (her zaman okunur); menü dışındaki otomatik alanın türü okunan yazıdan çıkar ([ofParagraphs]).
         */
        fun of(area: ExtraArea): ScreenTextKind? = when (area.id) {
            GameAreaPresets.PHONE_ID -> PHONE
            GameAreaPresets.HELP_ID -> HELP
            MissionLine.AREA_ID -> MISSION
            else -> if (area.auto && area.menu) MENU else null
        }

        /**
         * Menü dışındaki otomatik alanın türü: tuş simgesi ya da tuş ipucu ("Press ✕ to jump", "R2 Aim") taşıyan, birden
         * çok parçalı ya da uzun (en az [HELP_WORDS] sözcük) yazı yardım/eylemdir; noktalama ile biten kısa tek cümle ve
         * görev fiiliyle başlayan noktalamasız hedef ("Get in the van", [isObjective]) görevdir; kısa tek satır (yer adı,
         * başlık) diğerdir.
         */
        fun ofParagraphs(paragraphs: List<String>): ScreenTextKind = ofParagraphs(paragraphs, objectives = true)

        /**
         * [objectives]: noktalamasız görev hedefi ([isObjective]) görev sayılır. Menü durumundaki alanın HUD denetimi
         * ([isHud]) saymaz: menü satırı da fiille başlayabilir ("Return to Game").
         */
        fun ofParagraphs(paragraphs: List<String>, objectives: Boolean): ScreenTextKind {
            if (paragraphs.any { it.contains(ButtonIcons.MARKER) || ButtonPrompts.isPrompt(IconText.plain(it)) }) return HELP
            val words = paragraphs.sumOf { p -> IconText.plain(p).split(Regex("\\s+")).count { it.isNotEmpty() } }
            if (paragraphs.size >= 2 || words >= HELP_WORDS) return HELP
            // Tek, en az iki sözcüklü, noktalama ile biten cümle görev/hedef yazısıdır ("Follow Paulie to the car.").
            val sentence = paragraphs.singleOrNull()?.let { IconText.plain(it).trim().trim('"', '\'', '“', '”', '‘', '’', ' ') }
            if (sentence != null && words >= 2 && sentence.lastOrNull() in setOf('.', '!', '?')) return MISSION
            return if (objectives && paragraphs.size == 1 && isObjective(paragraphs[0])) MISSION else OTHER
        }

        /**
         * Görev hedefini açan fiiller (GTA 6: "Get in the van", "Retrieve the cash bag", "Enter the smoke", "Follow Boot").
         * Dört platformda aynı liste; ortak deneme dosyası map-card-kind.json ("objectiveVerbs").
         */
        val OBJECTIVE_VERBS = setOf(
            "approach", "board", "break", "bring", "catch", "chase", "check", "climb", "collect", "defend", "deliver", "destroy",
            "drive", "eliminate", "enter", "escape", "evade", "exit", "find", "follow", "get", "go", "grab", "head", "help",
            "hide", "inspect", "investigate", "kill", "leave", "locate", "lose", "meet", "open", "park", "pick", "protect",
            "pursue", "reach", "rescue", "retrieve", "return", "search", "shoot", "speak", "steal", "survive", "tail", "take",
            "talk", "track", "wait",
        )

        /** GPS yön sözcükleri: "Head Left", "Go Straight" görev değildir ("Turn", "Keep" listede yok). */
        private val DIRECTION_WORDS = setOf("left", "right", "ahead", "around", "straight", "back", "u-turn")

        /**
         * Noktalamasız görev hedefi (CS-J2BUG2, Android beta.126, GTA 6 Bölüm 3): büyük harfle başlayan, küçük harf taşıyan,
         * en az iki, [HELP_WORDS]'ten az sözcüklü, görev fiiliyle ([OBJECTIVE_VERBS]) başlayan tek satır. GTA 6 hedefleri
         * nokta koymuyor; "diğer" sayılıp kullanıcıda Diğer kapalıyken "kapalı tür (OTHER)" ile atılıyordu. GPS yönleri
         * ("Keep Left", "Turn Right"), bildirimler ("Map updated", "Workout complete"), iki nokta taşıyan satır ve tuş ipucu
         * sayılmaz. Mac/iPhone (isObjective) ve Windows (IsObjective) aynı.
         */
        fun isObjective(text: String): Boolean {
            if (text.contains(ButtonIcons.MARKER) || ButtonPrompts.isPrompt(IconText.plain(text))) return false
            val plain = IconText.plain(text).trim().trim('"', '\'', '“', '”', '‘', '’', ' ')
            val words = plain.split(Regex("\\s+")).filter { it.isNotEmpty() }.map { it.lowercase() }
            if (words.size !in 2 until HELP_WORDS || plain.contains(':') || plain.firstOrNull()?.isUpperCase() != true ||
                plain.none { it.isLowerCase() } || words[0] !in OBJECTIVE_VERBS) return false
            return !words.drop(1).all { it in DIRECTION_WORDS }
        }

        /**
         * Haritanın görev kartı sütunu (karede oran): GTA 6 haritasında kart sağ ortada durur (başlık x≈0,55-0,58, açıklama
         * satırları x 0,548-0,80, y 0,36-0,60; CS-8H8GWC kart izleri). Sekmeler (üstte) ve tuş çubuğu (altta) dışında kalır.
         */
        const val CARD_LEFT = 0.48
        const val CARD_RIGHT = 0.84
        const val CARD_TOP = 0.33
        const val CARD_BOTTOM = 0.68

        /**
         * Harita açıkken kartın sütununda okunan düz yazı kartın açıklamasıdır (CS-8H8GWC, Android beta.126 realme, GTA 6;
         * "Tuş ipuçlarını da çevir" kapalı): kartın başlığı okumaya girmeyince [MissionCard] tanınmıyor, açıklama ("A damaged
         * van pulled into this…", "help delivering product for c…", "All key valuables found…") yalnız uzunluğu ya da parça
         * sayısı yüzünden [ofParagraphs]'ta yardım sayılıp "kapalı tür (HELP)" ile atılıyordu; ayarın notu "görev kartları
         * çevrilir" diyor. Tuş simgeli/tuş ipuçlu ya da tuş çubuğu satırı, küçük harfsiz yazı (sekmeler "JASON & LUCIA MAP
         * BRIEF", tuş çubuğu) ve sütun dışındaki yazı sayılmaz. Mac/iPhone (isMapCardText) ve Windows (IsMapCardText) aynı;
         * ortak deneme dosyası map-card-kind.json.
         */
        fun isMapCardText(paragraphs: List<String>, box: TextBox?): Boolean {
            if (box == null || paragraphs.isEmpty()) return false
            if (box.left < CARD_LEFT || box.right > CARD_RIGHT || box.top < CARD_TOP || box.bottom > CARD_BOTTOM) return false
            if (paragraphs.any { it.contains(ButtonIcons.MARKER) || ButtonPrompts.isPrompt(IconText.plain(it)) || isButtonBarLine(it) }) {
                return false
            }
            return paragraphs.any { p -> IconText.plain(p).any { it.isLowerCase() } }
        }

        /**
         * Menü dışındaki otomatik alanın türü, harita açıkken ([map]): [ofParagraphs] yalnız uzunluk ya da parça sayısı
         * yüzünden yardım dediyse ve yazı kartın açıklamasıysa ([isMapCardText]) görevdir. Harita dışında [ofParagraphs].
         */
        fun ofParagraphs(paragraphs: List<String>, box: TextBox?, map: Boolean): ScreenTextKind {
            val kind = ofParagraphs(paragraphs)
            return if (map && kind == HELP && isMapCardText(paragraphs, box)) MISSION else kind
        }

        /**
         * Tuş çubuğu satırı (#1662: Görev ve İpuçları › "Tuş ipuçlarını da çevir" kapalıyken çevrilmez): tuş simgeli ya da
         * tuş ipucu kalıbında satır ("RECENTER L3", "R3", "Press ✕ to jump"; [ButtonPrompts.isPrompt], [ButtonPrompts.isBarPiece])
         * ya da simgesi okunmamış BÜYÜK HARFLİ tuş çubuğu komutu ("ADD MARKER", "SET DESTINATION X", "EXIT (";
         * [UiCommands.translateCommand]). Küçük harfli kısa yazı (telefon mesajı "Exit") komut sayılmaz. Mac/iPhone ve
         * Windows aynı.
         */
        fun isButtonBarLine(text: String): Boolean {
            if (text.contains(ButtonIcons.MARKER)) return true
            val plain = IconText.plain(text).trim()
            if (plain.isEmpty()) return false
            if (ButtonPrompts.isPrompt(plain) || ButtonPrompts.isBarPiece(plain)) return true
            return plain.any { it.isLetter() } && plain == plain.uppercase() && UiCommands.translateCommand(plain) != null
        }

        /**
         * Okumadan tuş çubuğu satırları ([isButtonBarLine]) atılır: "Tuş ipuçlarını da çevir" kapalıyken hazır alanda (GTA 6
         * haritasında mesaj alanı sağ alttaki tuş çubuğunu da okuyor) ve menü dışındaki otomatik alanda (görev kartıyla aynı
         * okumaya düşen tuş satırı). Menü alanına uygulanmaz: oradaki tuş satırı alanı menü bileşeni olmaktan çıkarır
         * ([isHud], #1240). Hiçbir satır atılmazsa aynı okuma döner.
         */
        fun withoutButtonBar(reading: Reading): Reading {
            val kept = reading.lines.filter { !isButtonBarLine(it.text) }
            return if (kept.size == reading.lines.size) reading else Reading(kept)
        }

        /**
         * Hazır mesaj alanı (sağ alt, y 0,45-0,98) haritanın tuş çubuğunu okudu mu (#1717, beta.125 Windows + Xbox,
         * CS-YE6CTV): harita açıkken bu alanın okuması hiç çizilmez. #1738 alanı y 0,98'e uzatınca tuş çubuğunu
         * ("RECENTER … EXIT") da okuyordu; yazı tanıma çubuğu üstündeki yer adlarıyla ("STREETWEAR", "Bayside", kartın
         * "DONKS" etiketi) tek blokta birleştiriyor, Türkçe örtüler iki kat boyda (5,6-6,3) çizilip komşu tuşları ve
         * haritayı kapatıyordu. #1762'deki "tuş çubuğu otomatik alanda okunsun" kuralı yalnız o turda otomatik alan
         * önerildiyse işliyordu. Artık tuş çubuğu yalnız otomatik alandan gelir; o tur otomatik alan önerilmediyse tuş
         * çubuğu o tur çizilmez. Mac/iPhone ve Windows aynı.
         */
        fun dropsMapBar(area: ExtraArea, lines: List<String>): Boolean =
            area.id == GameAreaPresets.PHONE_ID && UiCommands.mentionsMapBar(lines)

        /** Bu alanın okumasından tuş çubuğu atılır mı ([withoutButtonBar]): yardım türü kapalı, alan hazır alan ya da menü dışı otomatik alan. */
        fun dropsButtonBar(area: ExtraArea, allows: (ScreenTextKind) -> Boolean): Boolean =
            !allows(HELP) && (GameAreaPresets.isPreset(area.id) || (area.auto && !area.menu))

        /**
         * Menü durumundaki alanın yazısı tuş ipucu ya da görev/HUD yazısı: bütün parçaları tuş ipucu ya da tuş simgeli, ya
         * da noktalamayla biten kısa tek cümle ([MISSION]). Böyle alan menü bileşeni sayılmaz ([ScreenTextDetector.markHud],
         * #1240; Mac/iPhone ve Windows ile aynı).
         */
        fun isHud(paragraphs: List<String>): Boolean =
            paragraphs.isNotEmpty() &&
                (paragraphs.all { it.contains(ButtonIcons.MARKER) || ButtonPrompts.isPrompt(IconText.plain(it)) } ||
                    ofParagraphs(paragraphs, objectives = false) == MISSION)
    }
}

/**
 * Otomatik ekran yazısında hangi türler çevrilir; yalnız "Ekran yazılarını otomatik çevir" açıkken geçerli. Eski
 * kurulumda kayıt yoktur, varsayılanla gelir: telefon, görev, yardım/eylemler açık; menüler ve diğerleri kapalı.
 */
data class ScreenTextKinds(
    val phone: Boolean = true,
    val mission: Boolean = true,
    val help: Boolean = true,
    val menus: Boolean = false,
    val other: Boolean = false,
) {
    /** Bu tür çevrilir mi. Ana ayar kapalıyken türler uygulanmaz (hazır alanlar ve telefon kendi ayarlarıyla çalışır). */
    fun allows(autoScreenText: Boolean, kind: ScreenTextKind): Boolean = !autoScreenText || when (kind) {
        ScreenTextKind.PHONE -> phone
        ScreenTextKind.MISSION -> mission
        ScreenTextKind.HELP -> help
        ScreenTextKind.MENU -> menus
        ScreenTextKind.OTHER -> other
    }

    /** GTA 6 telefonu okunur mu: kendi ayarı ya da otomatik ekran yazısında Telefon türü açık (Mac: readsGamePhone). */
    fun readsGamePhone(autoReadGamePhone: Boolean, autoScreenText: Boolean): Boolean = autoReadGamePhone || (autoScreenText && phone)
}
