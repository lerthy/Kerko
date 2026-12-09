import Foundation

nonisolated extension String {
    /// A lowercase, accent-free form used only for matching (never for display or storage).
    /// Apple's diacritic folding doesn't cover letters that aren't "base + accent" (Đ, Ł, Ø, ı, ß…), which matter
    /// for Balkan and Turkish names, so those are folded explicitly. "dj" is folded to "d" because Đ is commonly
    /// typed as "dj" ("Djordjevic" for "Đorđević").
    var searchKey: String {
        var key = folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        for (from, to) in [("đ", "d"), ("ł", "l"), ("ø", "o"), ("ı", "i"), ("ß", "ss"), ("æ", "ae"), ("œ", "oe"), ("dj", "d")] {
            key = key.replacingOccurrences(of: from, with: to)
        }
        return key
    }

    /// Search that ignores case and diacritics, so "Elira" finds "Ëlira" and "Cabej" finds "Çabej".
    func matchesSearch(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        return searchKey.contains(q.searchKey)
    }
}
