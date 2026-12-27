// SPDX-License-Identifier: GPL-3.0-only

import Foundation

enum FrameoError: Error, Equatable {
    // Pairing
    case serviceUnavailable
    case codeRejected
    case frameNotResponding

    // Sending
    case localNetworkDenied
    case frameNotFound
    case notPaired
    case connectionLost
    case refused(code: Int)
    case photoUnreadable
    case cancelled

    case storageFailed
    case protocolViolation

    /// Refusals that apply to this iPhone rather than to a single photo, so
    /// offering the frame the next photo cannot help.
    var endsTransfer: Bool {
        switch self {
        case .refused(let code): code == 1 || code == 5 // UNAUTHORIZED, MISSING_PERMISSION
        case .photoUnreadable: false
        default: true
        }
    }

    var message: String {
        switch self {
        case .serviceUnavailable:
            "Nie można połączyć się z usługą Frameo. Sprawdź internet w telefonie i spróbuj ponownie."
        case .codeRejected:
            "Kod jest nieprawidłowy albo wygasł. Wyświetl na ramce nowy kod i spróbuj ponownie."
        case .frameNotResponding:
            "Ramka nie odpowiada. Sprawdź, czy jest włączona i połączona z Wi-Fi."
        case .localNetworkDenied:
            "Aplikacja nie ma dostępu do sieci lokalnej. Włącz go w Ustawieniach telefonu: Aplikacje → Moje ramki → Sieć lokalna."
        case .frameNotFound:
            "Nie znaleziono ramki. Sprawdź, czy jest włączona i czy telefon jest w tej samej sieci Wi-Fi."
        case .notPaired:
            "Ramka nie rozpoznaje tego telefonu. Usuń ją z listy i dodaj ponownie."
        case .connectionLost:
            "Połączenie z ramką zostało przerwane."
        case .refused(code: 1), .refused(code: 5):
            "Ramka nie pozwala na wysyłanie zdjęć z tego telefonu."
        case .refused:
            "Ramka nie przyjęła wszystkich zdjęć. Sprawdź, czy ma wolne miejsce."
        case .photoUnreadable:
            "Nie udało się odczytać zdjęcia."
        case .cancelled:
            "Wysyłanie zatrzymane."
        case .storageFailed:
            "Nie udało się zapisać ramek w telefonie. Spróbuj ponownie."
        case .protocolViolation:
            "Ramka odpowiedziała w nieoczekiwany sposób. Uruchom ją ponownie i spróbuj jeszcze raz."
        }
    }
}
