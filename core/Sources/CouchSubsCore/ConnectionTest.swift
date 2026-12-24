// SPDX-License-Identifier: AGPL-3.0-only

import Foundation

/// Kurulumun son adımındaki "Bağlantı Testi" (Mac): görüntünün kaynağı, çeviri ve altyazının göründüğü yer. Tikler
/// eskiden kayda bakıyordu (PS5 kayıtlı, motor seçili) ve hiçbir şey denenmeden yeşildi; artık her satır kendi denemesinin
/// sonucunu gösterir. Kayıtlı ama denenmemiş olan bekler.
public struct ConnectionTest: Equatable, Sendable {
    public enum Outcome: Equatable, Sendable {
        /// Henüz denenmedi.
        case waiting
        /// Şimdi deneniyor.
        case running
        case passed
        /// Olmadı; nedeni kullanıcıya yazılır.
        case failed(String)
    }

    /// Satırın çizimi: tik, sırası gelen (vurgulu) ya da sıradaki.
    public enum Mark: Equatable, Sendable { case done, current, todo }

    public var picture = Outcome.waiting
    public var translation = Outcome.waiting
    public var subtitle = Outcome.waiting

    public init() {}

    public var outcomes: [Outcome] { [picture, translation, subtitle] }

    /// Satırların işaretleri: yalnız başarılı deneme tik alır; başarılı olmayan ilk satır vurgulanır.
    public var marks: [Mark] {
        let first = outcomes.firstIndex { $0 != .passed }
        return outcomes.enumerated().map { index, outcome in
            outcome == .passed ? .done : index == first ? .current : .todo
        }
    }
}
