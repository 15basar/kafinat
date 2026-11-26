// Contracts.swift — Kafinaat sözleşmesi (Dalga 0)
// Sahip: Opus. Başka hiçbir ajan bu dosyayı değiştiremez.
// Ayrıntılı anlamlar için: CONTRACTS.md
//
// Bu dosyada yalnızca tipler, protokoller ve sabitler vardır; uygulama kodu yoktur.

import Foundation
import Observation

// MARK: - SessionDuration

/// Bir oturumun süresi. Hazır seçenekler + süresiz + özel (1–1440 dk).
///
/// `-t` saniye karşılığı (CONTRACTS.md §2):
/// - `.minutes30` → 1800, `.hour1` → 3600, `.hours2` → 7200, `.hours4` → 14400
/// - `.custom(minutes: m)` → m * 60   (m yalnızca `customMinutesRange` içinde geçerlidir)
/// - `.indefinite` → `-t` bayrağı YOK
public enum SessionDuration: Sendable, Hashable, Codable {
    case minutes30
    case hour1
    case hours2
    case hours4
    case indefinite
    case custom(minutes: Int)

    /// Özel süre için geçerli dakika aralığı (uçlar dahil).
    public static let customMinutesRange: ClosedRange<Int> = 1...1440

    /// Paneldeki kapsüllerin soldan sağa sırası.
    public static let presets: [SessionDuration] = [
        .minutes30, .hour1, .hours2, .hours4, .indefinite,
    ]
}

// MARK: - SessionState

/// Denetleyicinin gözlemlenebilir durumu.
public enum SessionState: Sendable, Equatable {
    /// Canlı `caffeinate` alt süreci yok.
    case idle
    /// Tam 1 canlı `caffeinate` alt süreci var.
    /// `endsAt`: süreli oturumda bitiş anı (başlatma anı + süre), süresizde `nil`.
    case running(endsAt: Date?)
}

// MARK: - CaffeinateError

/// `start` hataları. Hata fırlatıldığında durum her zaman `.idle`'dır.
public enum CaffeinateError: Error, Sendable, Equatable {
    /// `.custom(minutes:)` değeri `customMinutesRange` dışında.
    case invalidCustomMinutes(Int)
    /// `/usr/bin/caffeinate` bulunamadı ya da çalıştırılabilir değil.
    case executableMissing
    /// Süreç başlatılamadı (posix_spawn / Process hatası). `errno` değeri taşınır.
    case spawnFailed(errno: Int32)
}

// MARK: - CaffeinateControlling (Hydrogen uygular: CaffeinateController)

/// `caffeinate` alt sürecinin tek sahibi. Tüm API ana aktörde çağrılır.
/// Somut tip: `public final class CaffeinateController: CaffeinateControlling` + `public init()`.
/// Süreç başına en fazla 1 örnek oluşturulur.
@MainActor
public protocol CaffeinateControlling: AnyObject {
    /// Güncel durum. Her zaman gerçek alt süreç durumunu yansıtır.
    var state: SessionState { get }

    /// Canlı alt sürecin PID'i; `.idle` iken `nil`. Yalnızca teşhis/test içindir.
    var childPID: Int32? { get }

    /// Her durum geçişinde ana aktörde 1 kez çağrılır (CONTRACTS.md §4).
    var onChange: (@MainActor (SessionState) -> Void)? { get set }

    /// Varsa eski süreci durdurup toplar, sonra yenisini başlatır.
    /// Döndüğünde durum `.running(...)` olur; hata fırlatırsa `.idle`.
    func start(_ duration: SessionDuration) throws(CaffeinateError)

    /// SIGTERM → en fazla 1 sn bekle → SIGKILL → reap. Eşzamanlıdır:
    /// döndüğünde alt süreç ölmüş ve toplanmıştır, durum `.idle`'dır.
    /// `.idle` iken çağrılırsa hiçbir şey yapmaz.
    func stop()
}

// MARK: - PreferencesStoring (Carbon uygular: Preferences)

/// Hatırlama tiki ve son süre. Somut tip:
/// `public final class Preferences: PreferencesStoring` + `public init(defaults: UserDefaults = .standard)`.
@MainActor
public protocol PreferencesStoring: AnyObject {
    /// "Son süreyi hatırla" tiki. UserDefaults anahtarı: `rememberLastDuration`. Varsayılan `false`.
    /// `false` yapıldığında kayıtlı `lastDuration` silinir.
    var rememberLastDuration: Bool { get set }

    /// Son seçilen süre. UserDefaults anahtarı: `lastDuration` (JSON `Data`).
    /// Tik kapalıyken getter `nil` döner, setter hiçbir şey yapmaz.
    /// Çözülemeyen ya da aralık dışı özel değer `nil` sayılır.
    var lastDuration: SessionDuration? { get set }
}

// MARK: - AppStateModel (Opus uygular: AppState; Neon arayüzü buna/mock'a bağlar)

/// Arayüzün gördüğü tek model. Arayüz Core denetleyicisine doğrudan erişmez.
@available(macOS 14.0, *)
@MainActor
public protocol AppStateModel: AnyObject, Observable {
    /// Denetleyicinin durumu (aynen yansıtılır).
    var sessionState: SessionState { get }

    /// Çalışan oturumun süresi; `.idle` iken `nil`. Dolu kapsül budur.
    var activeDuration: SessionDuration? { get }

    /// Hatırlanan ama çalışmayan süre (açılışta "hazır gelen"). Otomatik başlatılmaz.
    var preparedDuration: SessionDuration? { get }

    /// Hatırlama tiki (Preferences'a yazılır).
    var rememberLastDuration: Bool { get set }

    /// Son `start` hatası; başarılı başlatma ya da durdurmada `nil` olur.
    var lastError: CaffeinateError? { get }

    /// Kapsül/özel süre tıklaması: aktif süreye tekrar tıklanırsa durdurur,
    /// başka bir süreyse (yeniden) başlatır.
    func select(_ duration: SessionDuration)

    /// Kısayol (⌃⌥⌘K): çalışıyorsa durdurur; değilse hatırlanan süreyle,
    /// yoksa `.indefinite` ile başlatır.
    func toggle()

    /// Koşulsuz durdurur (Çık öncesi de çağrılır).
    func stop()
}
