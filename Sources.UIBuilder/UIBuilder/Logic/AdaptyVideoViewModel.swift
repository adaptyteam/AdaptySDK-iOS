//
//  AdaptyUIVideoViewModel.swift
//
//
//  Created by Aleksey Goncharov on 15.08.2024.
//

#if canImport(UIKit)

import AVKit
import SwiftUI

/// Plays a video according to `VC.Playback`:
/// - holds the first frame for `startDelay`, plays `loopCount` loops (forever when `.infinite`)
///   with `loopDelay` on the last frame between loops, and stops on the last frame;
/// - `onPlayToEnd` is called at the end of every loop;
/// - `start()` always begins from the first frame, with the start delay and the full loop count.
@MainActor
class AdaptyUIVideoPlayerManager: NSObject, ObservableObject {
    enum PlayerState {
        case invalid

        case loading
        case ready
        case failed(String)

        var title: String {
            switch self {
            case .invalid: "Invalid"
            case .loading: "Loading"
            case .ready: "Ready"
            case .failed(let error): "Failed: \(error)"
            }
        }

        var isReady: Bool {
            if case .ready = self {
                return true
            } else {
                return false
            }
        }
    }

    @Published var playerState: PlayerState = .invalid
    @Published var player: AVPlayer?

    private var playerStatusObservation: NSKeyValueObservation?
    private nonisolated(unsafe) var endObserver: (any NSObjectProtocol)?
    var onPlayToEnd: (() -> Void)?

    private let playback: VC.Playback
    private var isStarted = false
    private var finishedLoops: UInt = 0
    private var pendingPlay: DispatchWorkItem?

    /// Creates the player paused, `start()` begins playback.
    init(
        asset: AVAsset,
        playback: VC.Playback
    ) {
        self.playback = playback

        let newItem = AVPlayerItem(asset: asset)
        let newPlayer = AVPlayer(playerItem: newItem)
        newPlayer.isMuted = true

        player = newPlayer

        super.init()

        // Without a delay the next loop follows seamlessly; otherwise the player rests on the last frame.
        newPlayer.actionAtItemEnd = playback.playOnce || playback.loopDelay > 0 ? .pause : .none

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: newItem,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.didPlayToEnd()
            }
        }

        playerStatusObservation = newItem.observe(
            \.status,
            options: [.new, .initial],
            changeHandler: { [weak self] item, _ in
                DispatchQueue.main.async { [weak self] in
                    self?.playerStatusDidChange(item.status, item: item)
                }
            }
        )
    }

    func start() {
        stop()
        isStarted = true
        finishedLoops = 0
        playFromBeginning(after: playback.startDelay, rewindFirst: true)
    }

    func stop() {
        isStarted = false
        pendingPlay?.cancel()
        pendingPlay = nil
        player?.pause()
    }

    private func didPlayToEnd() {
        guard isStarted else { return }
        finishedLoops += 1

        if let loopCount = playback.finiteLoopCountOrNil, finishedLoops >= loopCount {
            player?.pause()
        } else {
            playFromBeginning(after: playback.loopDelay, rewindFirst: false)
        }
        onPlayToEnd?()
    }

    /// - Parameter rewindFirst: which frame is shown during the delay: the first one, or the current one.
    private func playFromBeginning(after delay: TimeInterval, rewindFirst: Bool) {
        if rewindFirst || delay <= 0 { player?.seek(to: .zero) }
        guard delay > 0 else {
            player?.play()
            return
        }

        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            pendingPlay = nil
            if !rewindFirst { player?.seek(to: .zero) }
            player?.play()
        }
        pendingPlay = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func playerStatusDidChange(
        _ status: AVPlayerItem.Status,
        item: AVPlayerItem
    ) {
        switch status {
        case .unknown:
            Log.ui.verbose("#AdaptyUIVideoPlayerManager# playerStatusDidChange = unknown")
            playerState = .loading
        case .readyToPlay:
            Log.ui.verbose("#AdaptyUIVideoPlayerManager# playerStatusDidChange = readyToPlay")
            playerState = .ready
        case .failed:
            if let error = item.error {
                Log.ui.verbose("#AdaptyUIVideoPlayerManager# playerStatusDidChange = error: \(error.localizedDescription)")
                playerState = .failed(error.localizedDescription)
            } else {
                Log.ui.verbose("#AdaptyUIVideoPlayerManager# playerStatusDidChange = unknown error")
                playerState = .failed("unknown error")
            }
        @unknown default:
            break
        }
    }

    deinit {
        playerStatusObservation?.invalidate()
        playerStatusObservation = nil
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
    }
}

#endif
