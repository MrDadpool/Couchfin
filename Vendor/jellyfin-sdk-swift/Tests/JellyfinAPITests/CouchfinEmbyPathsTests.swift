//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

@testable import JellyfinAPI
import Foundation
import Testing

struct EmbyPathsTests {

    private let user = "u1"
    private let hexID = "0123456789abcdef0123456789abcdef"

    private func rewrite(_ path: String, _ method: String = "GET", userId: String? = nil) -> String {
        EmbyPaths.rewrite(
            path: path,
            method: method,
            query: userId.map { [URLQueryItem(name: "userId", value: $0)] } ?? [],
            userID: user
        )
    }

    @Test func userScopedEndpoints() {
        #expect(rewrite("/UserViews") == "/Users/u1/Views")
        #expect(rewrite("/Users/Me") == "/Users/u1")
        #expect(rewrite("/UserImage", userId: "u2") == "/Users/u2/Images/Primary")
        #expect(rewrite("/UserItems/Resume") == "/Users/u1/Items/Resume")
        #expect(rewrite("/Items/Latest") == "/Users/u1/Items/Latest")
        #expect(rewrite("/Items") == "/Users/u1/Items")
        #expect(rewrite("/Items/1234") == "/Users/u1/Items/1234")
        #expect(rewrite("/Items/\(hexID)") == "/Users/u1/Items/\(hexID)")
        #expect(rewrite("/Items/1234/LocalTrailers") == "/Users/u1/Items/1234/LocalTrailers")
        #expect(rewrite("/Items/1234/SpecialFeatures") == "/Users/u1/Items/1234/SpecialFeatures")
        #expect(rewrite("/UserItems/1234/UserData", "POST") == "/Users/u1/Items/1234/UserData")
        #expect(rewrite("/UserPlayedItems/1234", "POST") == "/Users/u1/PlayedItems/1234")
        #expect(rewrite("/UserPlayedItems/1234", "DELETE") == "/Users/u1/PlayedItems/1234")
        #expect(rewrite("/UserFavoriteItems/1234", "POST") == "/Users/u1/FavoriteItems/1234")
    }

    @Test func queryUserWinsAndBasePathKept() {
        #expect(rewrite("/UserViews", userId: "q9") == "/Users/q9/Views")
        #expect(rewrite("/emby/Items/1234") == "/emby/Users/u1/Items/1234")
    }

    @Test func sharedPathsUnchanged() {
        #expect(rewrite("/Items/1234/PlaybackInfo", "POST") == "/Items/1234/PlaybackInfo")
        #expect(rewrite("/Items/1234/Images/Primary") == "/Items/1234/Images/Primary")
        #expect(rewrite("/Items/Filters") == "/Items/Filters")
        #expect(rewrite("/Items/1234", "DELETE") == "/Items/1234")
        #expect(rewrite("/Shows/NextUp") == "/Shows/NextUp")
        #expect(rewrite("/Sessions/Playing/Progress", "POST") == "/Sessions/Playing/Progress")
        #expect(rewrite("/Videos/1234/stream") == "/Videos/1234/stream")
        #expect(rewrite("/Users/u1/Items/1234") == "/Users/u1/Items/1234")
        #expect(rewrite("/Users/AuthenticateByName", "POST") == "/Users/AuthenticateByName")
    }

    @Test func noUserLeavesPathAlone() {
        #expect(EmbyPaths.rewrite(path: "/UserViews", method: "GET", query: [], userID: nil) == "/UserViews")
    }
}
