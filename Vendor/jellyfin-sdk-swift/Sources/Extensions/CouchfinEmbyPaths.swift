//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import Foundation

/// Couchfin: maps the request paths the Jellyfin SDK builds (Jellyfin 10.9 and later moved per-user
/// endpoints to `/UserViews`, `/UserItems/…` and `/Items?userId=`) to the user-scoped paths Emby 4.x serves
/// (`/Users/{id}/…`). Paths both servers share pass through unchanged.
///
/// Sources: dev.emby.media REST reference (UserViewsService, UserLibraryService, ItemsService,
/// PlaystateService, UserService).
public enum EmbyPaths {

    /// Returns the Emby path for a Jellyfin path, or `path` unchanged.
    ///
    /// - Parameters:
    ///   - path: the URL path, including any base path the server is reached under (such as `/emby`).
    ///   - method: the HTTP method; only reads are mapped for a bare item path, so an admin delete stays put.
    ///   - query: the request's query items, read for `userId`.
    ///   - userID: the signed-in user, used when the query has no `userId`.
    public static func rewrite(path: String, method: String, query: [URLQueryItem], userID: String?) -> String {
        let queryUserID = query.first { $0.name.caseInsensitiveCompare("userId") == .orderedSame }?.value
        guard let user = (queryUserID ?? userID).flatMap({ $0.isEmpty ? nil : $0 }) else { return path }

        let components = path.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        // The last segments decide the endpoint; anything before them is the server's base path.
        func tail(_ count: Int) -> [String] { Array(components.suffix(count)) }
        func prefix(dropping count: Int) -> String { components.dropLast(count).joined(separator: "/") }
        let isRead = method.uppercased() == "GET"

        let last1 = tail(1)
        let last2 = tail(2)
        let last3 = tail(3)

        if last1 == ["UserViews"] {
            return prefix(dropping: 1) + "/Users/\(user)/Views"
        }

        if last1 == ["UserImage"], isRead {
            return prefix(dropping: 1) + "/Users/\(user)/Images/Primary"
        }

        if last2 == ["Users", "Me"] {
            return prefix(dropping: 2) + "/Users/\(user)"
        }

        if last2 == ["UserItems", "Resume"] {
            return prefix(dropping: 2) + "/Users/\(user)/Items/Resume"
        }

        if last2 == ["Items", "Latest"] {
            return prefix(dropping: 2) + "/Users/\(user)/Items/Latest"
        }

        if last1 == ["Items"], isRead, !isUserScoped(components, droppingLast: 1) {
            return prefix(dropping: 1) + "/Users/\(user)/Items"
        }

        if last2.count == 2, last2[0] == "UserPlayedItems", isItemID(last2[1]) {
            return prefix(dropping: 2) + "/Users/\(user)/PlayedItems/\(last2[1])"
        }

        if last2.count == 2, last2[0] == "UserFavoriteItems", isItemID(last2[1]) {
            return prefix(dropping: 2) + "/Users/\(user)/FavoriteItems/\(last2[1])"
        }

        if last3.count == 3, last3[0] == "UserItems", isItemID(last3[1]), ["UserData", "Rating"].contains(last3[2]) {
            return prefix(dropping: 3) + "/Users/\(user)/Items/\(last3[1])/\(last3[2])"
        }

        if last3.count == 3, last3[0] == "Items", isItemID(last3[1]),
           ["LocalTrailers", "SpecialFeatures", "Intros"].contains(last3[2]),
           !isUserScoped(components, droppingLast: 3)
        {
            return prefix(dropping: 3) + "/Users/\(user)/Items/\(last3[1])/\(last3[2])"
        }

        if last2.count == 2, last2[0] == "Items", isItemID(last2[1]), isRead, !isUserScoped(components, droppingLast: 2) {
            return prefix(dropping: 2) + "/Users/\(user)/Items/\(last2[1])"
        }

        return path
    }

    /// Emby item IDs are numbers; Jellyfin's are 32 hex digits, sometimes dashed. Words such as `Latest`
    /// or `Filters` are endpoints, not items.
    static func isItemID(_ value: String) -> Bool {
        guard !value.isEmpty else { return false }

        if value.allSatisfy(\.isNumber) {
            return true
        }

        let hex = value.replacingOccurrences(of: "-", with: "")
        return hex.count == 32 && hex.allSatisfy(\.isHexDigit)
    }

    /// Already `/Users/{id}/…`: leave it alone.
    private static func isUserScoped(_ components: [String], droppingLast count: Int) -> Bool {
        let head = components.dropLast(count)
        return head.count >= 2 && head[head.count - 2] == "Users"
    }
}
