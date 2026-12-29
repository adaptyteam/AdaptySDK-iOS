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
/// - a new view begins from the first frame, with the start delay and the full loop count;
/// - pauses while every view that shows the video is out of its window, then goes on from
///   the same point, be it a frame or the rest of a delay.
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
    private enum Phase {
        case idle
        /// The next loop begins in `left` seconds.
        case waiting(left: TimeInterval)
        case playing
        case finished
    }

    private var phase: Phase = .idle
    private var isPaused = true
    private var finishedLoops: UInt = 0
    private var pendingPlay: (work: DispatchWorkItem, deadline: DispatchTime)?

    /// One element can be shown by several views, for example while SwiftUI replaces its view.
    private var knownViews = Set<ObjectIdentifier>()
    private var activeViews = Set<ObjectIdentifier>()

    /// Creates the player paused, it plays once a view appears on screen.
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

    /// The first activation of a view starts playback, the next ones resume it.
    func setActive(_ isActive: Bool, view: ObjectIdentifier) {
        if isActive {
            guard activeViews.insert(view).inserted else { return }
            if knownViews.insert(view).inserted {
                start()
            } else {
                resume()
            }
        } else if activeViews.remove(view) != nil, activeViews.isEmpty {
            pause()
        }
    }

    /// The view is gone for good.
    func forget(view: ObjectIdentifier) {
        setActive(false, view: view)
        knownViews.remove(view)
    }

    /// From the first frame, with the start delay and the full loop count.
    func start() {
        pause()
        finishedLoops = 0
        phase = .waiting(left: playback.startDelay)
        if playback.startDelay > 0 { player?.seek(to: .zero) }
        resume()
    }

    func resume() {
        guard isPaused else { return }
        isPaused = false
        switch phase {
        case let .waiting(left): playLoop(after: left)
        case .playing: player?.play()
        case .idle, .finished: break
        }
    }

    func pause() {
        isPaused = true
        if let pendingPlay {
            pendingPlay.work.cancel()
            let left = Double(pendingPlay.deadline.uptimeNanoseconds) - Double(DispatchTime.now().uptimeNanoseconds)
            phase = .waiting(left: max(0, left / 1_000_000_000))
            self.pendingPlay = nil
        }
        player?.pause()
    }

    private func didPlayToEnd() {
        guard case .playing = phase else { return }
        finishedLoops += 1

        if let loopCount = playback.finiteLoopCountOrNil, finishedLoops >= loopCount {
            phase = .finished
            player?.pause()
        } else {
            phase = .waiting(left: playback.loopDelay)
            // The end may be reported just after the pause; the next loop then waits for `resume()`.
            if !isPaused { playLoop(after: playback.loopDelay) }
        }
        onPlayToEnd?()
    }

    private func playLoop(after delay: TimeInterval) {
        guard delay > 0 else {
            phase = .playing
            player?.seek(to: .zero)
            player?.play()
            return
        }

        let work = DispatchWorkItem { [weak self] in
            self?.pendingPlay = nil
            self?.playLoop(after: 0)
        }
        let deadline = DispatchTime.now() + delay
        pendingPlay = (work, deadline)
        DispatchQueue.main.asyncAfter(deadline: deadline, execute: work)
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
