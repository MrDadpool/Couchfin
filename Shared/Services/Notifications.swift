//
// Couchfin is subject to the terms of the Mozilla Public
// License, v2.0. If a copy of the MPL was not distributed with this
// file, you can obtain one at https://mozilla.org/MPL/2.0/.
//
// Copyright (c) 2026 Jellyfin & Jellyfin Contributors
//

import AVFoundation
import Combine
import FactoryKit
import Foundation
import JellyfinAPI
import SwiftUI

extension Container {

    var notificationCenter: Factory<NotificationCenter> {
        self { NotificationCenter.default }.singleton
    }
}

enum Notifications {

    typealias Keys = _AnyKey

    class _AnyKey {

        typealias Key = Notifications.Key
    }

    class Key<Payload>: _AnyKey {

        @Injected(\.notificationCenter)
        private var notificationCenter

        let name: Notification.Name
        let decodeStrategy: ([AnyHashable: Any]) -> Payload?

        static func defaultDecodeStrategy(userInfo: [AnyHashable: Any]) -> Payload? {
            if let payload = userInfo["payload"] as? Payload {
                return payload
            }

            return nil
        }

        var rawValue: String {
            name.rawValue
        }

        convenience init(_ string: String) {
            self.init(Notification.Name(string))
        }

        init(
            _ name: Notification.Name,
            decodeStrategy: (([AnyHashable: Any]) -> Payload?)? = nil
        ) {
            self.name = name
            self.decodeStrategy = decodeStrategy ?? Self.defaultDecodeStrategy
        }

        func post(_ payload: Payload) {
            notificationCenter
                .post(
                    name: name,
                    object: nil,
                    userInfo: ["payload": payload]
                )
        }

        func post() where Payload == Void {
            notificationCenter
                .post(
                    name: name,
                    object: nil,
                    userInfo: nil
                )
        }

        var publisher: AnyPublisher<Payload, Never> {
            notificationCenter
                .publisher(for: name)
                .compactMap { output in
                    if Payload.self == Void.self {
                        return () as? Payload
                    }

                    guard let userInfo = output.userInfo else {
                        return nil
                    }

                    return self.decodeStrategy(userInfo)
                }
                .eraseToAnyPublisher()
        }
    }

    static subscript<Payload>(key: Key<Payload>) -> Key<Payload> {
        key
    }
}

// MARK: - Keys

extension Notifications.Key {

    // MARK: - App Flow

    static var didPurge: Key<Void> {
        Key("didPurge")
    }

    static var didChangeServerConnection: Key<ServerConnection> {
        Key("didChangeServerConnection")
    }

    /// Couchfin: the app's audio session went from inactive to active (see `NowPlayableObserver`).
    static var couchfinAudioSessionDidActivate: Key<Void> {
        Key("couchfinAudioSessionDidActivate")
    }

    /// Couchfin: an episode was removed from Next Up. The payload is its item ID.
    static var couchfinNextUpItemHidden: Key<String> {
        Key("couchfinNextUpItemHidden")
    }

    static var didRequestGlobalRefresh: Key<Void> {
        Key("didRequestGlobalRefresh")
    }

    static var recordingTimersDidChange: Key<Void> {
        Key("recordingTimersDidChange")
    }

    static var savedFiltersDidChange: Key<Void> {
        Key("savedFiltersDidChange")
    }

    // MARK: - Server

    static var didConnectToServer: Key<ServerState> {
        Key("didConnectToServer")
    }

    static var didDeleteServer: Key<ServerState> {
        Key("didDeleteServer")
    }

    // MARK: - User

    static var didAddServerUser: Key<UserDto> {
        Key("didAddServerUser")
    }

    // MARK: - Playback

    static var didStartPlayback: Key<Void> {
        Key("didStartPlayback")
    }

    #if !os(macOS)
    static var interruption: Key<Void> {
        Key(AVAudioSession.interruptionNotification)
    }
    #endif

    // MARK: - UIAccessibility

    // MARK: - UIApplication

    static var applicationDidBecomeActive: Key<Void> {
        Key(UIApplication.didBecomeActiveNotification)
    }

    static var applicationDidEnterBackground: Key<Void> {
        Key(UIApplication.didEnterBackgroundNotification)
    }

    static var applicationWillEnterForeground: Key<Void> {
        Key(UIApplication.willEnterForegroundNotification)
    }

    static var applicationWillResignActive: Key<Void> {
        Key(UIApplication.willResignActiveNotification)
    }

    static var applicationWillTerminate: Key<Void> {
        Key(UIApplication.willTerminateNotification)
    }

    static var sceneDidEnterBackground: Key<Void> {
        Key(UIScene.didEnterBackgroundNotification)
    }

    static var sceneWillEnterForeground: Key<Void> {
        Key(UIScene.willEnterForegroundNotification)
    }

    // Couchfin: macOS has no AVAudioSession.
    #if os(tvOS)
    static var avAudioSessionInterruption: Key<(AVAudioSession.InterruptionType, AVAudioSession.InterruptionOptions)> {
        Key(AVAudioSession.interruptionNotification) { userInfo in
            guard let rawValue = userInfo[AVAudioSessionInterruptionTypeKey] as? UInt,
                  let type = AVAudioSession.InterruptionType(rawValue: rawValue)
            else {
                return nil
            }

            let options = (userInfo[AVAudioSessionInterruptionOptionKey] as? UInt)
                .map(AVAudioSession.InterruptionOptions.init(rawValue:)) ?? []

            return (type, options)
        }
    }
    #elseif os(iOS)
    /// Couchfin: iOS 27 replaces the interruption notification. Sent when the audio session stops being active;
    /// `.system` means another app or the system took it (an interruption), `.app` means we deactivated it.
    static var avAudioSessionDidBecomeInactive: Key<AVAudioSession.DeactivationSource> {
        Key(AVAudioSession.didBecomeInactiveNotification) { userInfo in
            (userInfo[AVAudioSession.deactivationContextKey] as? AVAudioSession.DeactivationContext)?.source
        }
    }

    /// Couchfin: iOS 27. Sent when an interruption ends, with whether the system recommends resuming.
    static var avAudioSessionResumptionRecommendation: Key<AVAudioSession.ResumptionRecommendation> {
        Key(AVAudioSession.resumptionRecommendationNotification) { userInfo in
            (userInfo[AVAudioSession.resumptionContextKey] as? AVAudioSession.ResumptionContext)?.recommendation
        }
    }
    #endif

    #if !os(macOS)
    static var avAudioSessionRouteChange: Key<AVAudioSession.RouteChangeReason> {
        Key(AVAudioSession.routeChangeNotification) { userInfo in
            (userInfo[AVAudioSessionRouteChangeReasonKey] as? UInt).flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
        }
    }
    #endif
}
