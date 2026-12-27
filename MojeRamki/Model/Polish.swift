// SPDX-License-Identifier: GPL-3.0-only

enum Polish {
    /// "1 zdjęcie", "3 zdjęcia", "12 zdjęć", "22 zdjęcia".
    static func photos(_ count: Int) -> String {
        let isFew = (2...4).contains(count % 10) && !(12...14).contains(count % 100)
        return "\(count) \(count == 1 ? "zdjęcie" : isFew ? "zdjęcia" : "zdjęć")"
    }

    /// The form that follows "z", as in "2 z 6 zdjęć".
    static func ofPhotos(_ count: Int) -> String { "\(count) \(count == 1 ? "zdjęcia" : "zdjęć")" }
}
