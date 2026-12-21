import Foundation
import SwiftUI

/// All player-facing text in 22 languages. Language = `-lang xx` launch arg (screenshots) or the device's first preferred language.
enum L10n {
    static let languages = ["en","ru","de","fr","es","it","pt","nl","pl","tr","uk","sv","ja","ko","zh-Hans","zh-Hant","ar","th","vi","id","hi","ms"]

    static let code: String = {
        if let forced = Launch.value("-lang") { return forced }
        for pref in Locale.preferredLanguages {
            let p = pref.lowercased()
            if p.hasPrefix("zh") { return (p.contains("hant") || p.hasSuffix("-tw") || p.hasSuffix("-hk") || p.hasSuffix("-mo")) ? "zh-Hant" : "zh-Hans" }
            let base = String(p.prefix(while: { $0 != "-" && $0 != "_" }))
            if base == "nb" || base == "no" { continue }
            if languages.contains(base) { return base }
        }
        return "en"
    }()

    static var isRTL: Bool { code == "ar" }
    // Layout stays left-to-right in every language (boards, bars, maps); Arabic text itself still renders RTL.
    static var direction: LayoutDirection { .leftToRight }

    // keys: level, boss, tricky, win, next, home, tagline, play, undo, pebbles, hint, back
    private static let table: [String: [String]] = [
        "en": ["Level %d","Big garden","Tricky bed","Garden in bloom!","Next garden","Home","Garden Logic Puzzle","Play","Undo","Pebbles","Hint","Back"],
        "ru": ["Уровень %d","Большой сад","Хитрая грядка","Сад расцвёл!","Следующий сад","Домой","Садовая логика","Играть","Отмена","Камешки","Подсказка","Назад"],
        "de": ["Level %d","Großer Garten","Kniffliges Beet","Der Garten blüht!","Nächster Garten","Startseite","Garten-Logikrätsel","Spielen","Rückgängig","Kiesel","Tipp","Zurück"],
        "fr": ["Niveau %d","Grand jardin","Parterre rusé","Le jardin fleurit !","Jardin suivant","Accueil","Énigmes du jardin","Jouer","Annuler","Cailloux","Indice","Retour"],
        "es": ["Nivel %d","Gran jardín","Bancal difícil","¡El jardín florece!","Siguiente jardín","Inicio","Lógica del jardín","Jugar","Deshacer","Guijarros","Pista","Atrás"],
        "it": ["Livello %d","Grande giardino","Aiuola difficile","Il giardino fiorisce!","Giardino successivo","Home","Logica del giardino","Gioca","Annulla","Sassolini","Indizio","Indietro"],
        "pt": ["Nível %d","Grande jardim","Canteiro difícil","O jardim floresceu!","Próximo jardim","Início","Lógica do jardim","Jogar","Desfazer","Pedrinhas","Dica","Voltar"],
        "nl": ["Level %d","Grote tuin","Lastig bed","De tuin bloeit!","Volgende tuin","Home","Tuinlogica","Spelen","Ongedaan","Kiezels","Hint","Terug"],
        "pl": ["Poziom %d","Duży ogród","Trudna grządka","Ogród rozkwitł!","Następny ogród","Ekran główny","Ogrodowa logika","Graj","Cofnij","Kamyki","Podpowiedź","Wstecz"],
        "tr": ["Seviye %d","Büyük bahçe","Zorlu tarh","Bahçe çiçek açtı!","Sonraki bahçe","Ana sayfa","Bahçe Mantığı","Oyna","Geri al","Çakıllar","İpucu","Geri"],
        "uk": ["Рівень %d","Великий сад","Хитра грядка","Сад розквітнув!","Наступний сад","Додому","Садова логіка","Грати","Скасувати","Камінці","Підказка","Назад"],
        "sv": ["Nivå %d","Stor trädgård","Klurig rabatt","Trädgården blommar!","Nästa trädgård","Hem","Trädgårdslogik","Spela","Ångra","Småsten","Tips","Tillbaka"],
        "ja": ["レベル %d","大きな庭","むずかしい花壇","庭が満開！","次の庭へ","ホーム","お庭ロジックパズル","プレイ","取り消す","小石","ヒント","戻る"],
        "ko": ["레벨 %d","큰 정원","까다로운 화단","정원이 활짝 폈어요!","다음 정원","홈","정원 논리 퍼즐","플레이","되돌리기","조약돌","힌트","뒤로"],
        "zh-Hans": ["第 %d 关","大花园","难题花坛","花园盛开！","下一个花园","主页","花园逻辑谜题","开始","撤销","石子","提示","返回"],
        "zh-Hant": ["第 %d 關","大花園","難題花壇","花園盛開！","下一個花園","主頁","花園邏輯謎題","開始","復原","石子","提示","返回"],
        "ar": ["المستوى %d","حديقة كبيرة","حوض صعب","الحديقة أزهرت!","الحديقة التالية","الرئيسية","ألغاز الحديقة","العب","تراجع","حصى","تلميح","رجوع"],
        "th": ["ด่าน %d","สวนใหญ่","แปลงยาก","สวนบานสะพรั่ง!","สวนถัดไป","หน้าหลัก","ปริศนาสวน","เล่น","เลิกทำ","ก้อนกรวด","คำใบ้","กลับ"],
        "vi": ["Màn %d","Vườn lớn","Luống khó","Vườn nở hoa!","Vườn tiếp theo","Trang chủ","Đố vui khu vườn","Chơi","Hoàn tác","Sỏi","Gợi ý","Quay lại"],
        "id": ["Level %d","Taman besar","Bedeng sulit","Taman bermekaran!","Taman berikutnya","Beranda","Logika Taman","Main","Urungkan","Kerikil","Petunjuk","Kembali"],
        "hi": ["स्तर %d","बड़ा बगीचा","मुश्किल क्यारी","बगीचा खिल उठा!","अगला बगीचा","होम","बगीचा पहेली","खेलें","पूर्ववत","कंकड़","संकेत","वापस"],
        "ms": ["Tahap %d","Taman besar","Batas sukar","Taman berbunga!","Taman seterusnya","Utama","Logik Taman","Main","Buat asal","Kerikil","Petunjuk","Kembali"],
    ]
    private static func s(_ i: Int) -> String { (table[code] ?? table["en"]!)[i] }

    static func level(_ n: Int) -> String { String(format: s(0), n) }
    static var boss: String { s(1) }
    static var tricky: String { s(2) }
    static var win: String { s(3) }
    static var next: String { s(4) }
    static var home: String { s(5) }
    static var tagline: String { s(6) }
    static var play: String { s(7) }
    static var undo: String { s(8) }
    static var pebbles: String { s(9) }
    static var hint: String { s(10) }
    static var back: String { s(11) }
}

/// Meta-game strings (garden, shop, race, album…) loaded from l10n.json (22 languages, built by tools/l10n/strings.txt).
extension L10n {
    enum Key: String {
        case restore, upgrade, restoreHint, upgradeHint, gardenDone, race, seeds, album, shop, daily, settings, sound, music
        case restorePurchases, support, credits, privacy, mysterySeed, open, new, seedHow, seedHow2, claim, raceText, raceOver
        case raceIntro, start, albumPrize, starter, storeUnavailable, restored, thanks, magic, dailyText, dailyDone
        case outOf, buy, free, double, cleanStreak, share
        case howTo, rule1, rule2, rule3, tapPlant, gotIt, getCoins, adChoices, notEnough, rule1Two, ruleStone, ruleBoss, newRule, dailyStreak, nextIn, whyConflict, whyWrong, whyAuto, whyLast, whyConf, whyGroup, whyWhatIf, notifDaily, notifRace, albumDone, starChest, starChestText, keepStreak
        case purchasePending, restoredNone, gardenNum, gardenNext, allGardens, letsGo, planting, streakLost, map
        case ruleWhatIf, hintShow, reminders, vibration, gcSignIn
    }
    private static let meta: [String: [String: String]] = {
        guard let url = Bundle.main.url(forResource: "l10n", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let all = try? JSONDecoder().decode([String: [String: String]].self, from: data) else { return [:] }
        return all
    }()
    static func raw(_ key: String) -> String { meta[code]?[key] ?? meta["en"]?[key] ?? key }
    static func t(_ k: Key) -> String { raw(k.rawValue) }
    static func need(_ n: Int) -> String { String(format: raw("need"), n) }
    static func seedsLeft(_ n: Int) -> String { String(format: raw("seedsLeft"), n) }
    static func place(_ n: Int) -> String { String(format: raw("place"), n) }
    static func zoneName(_ z: Zone) -> String { raw("zone_\(z.rawValue)") }
    static func albumName(_ a: String) -> String { raw("album_\(a)") }
    static func decorName(_ id: String) -> String { raw("decor_\(id)") }
}
