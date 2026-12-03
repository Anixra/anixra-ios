import Foundation

/// Russian noun forms for counts: 1 серия, 2 серии, 5 серий. The UI shows real
/// counts from the API, so "1 серий" and "21 просмотров" are visible bugs, not
/// style. Kept as plain values so the rules can be tested without SwiftUI.
enum RussianPlural {
    static func episodes(_ count: Int) -> String {
        "\(count) \(form(count, one: "серия", few: "серии", many: "серий"))"
    }

    static func views(_ count: Int) -> String {
        "\(count) \(form(count, one: "просмотр", few: "просмотра", many: "просмотров"))"
    }

    static func bookmarks(_ count: Int) -> String {
        "\(count) \(form(count, one: "закладка", few: "закладки", many: "закладок"))"
    }

    static func records(_ count: Int) -> String {
        "\(count) \(form(count, one: "запись", few: "записи", many: "записей"))"
    }

    static func seconds(_ count: Int) -> String {
        "\(count) \(form(count, one: "секунда", few: "секунды", many: "секунд"))"
    }

    private static func form(
        _ count: Int,
        one: String,
        few: String,
        many: String
    ) -> String {
        let remainder = abs(count) % 100
        // 11–14 take the "many" form even though they end in 1–4.
        if (11...14).contains(remainder) {
            return many
        }
        switch remainder % 10 {
        case 1: return one
        case 2...4: return few
        default: return many
        }
    }
}
