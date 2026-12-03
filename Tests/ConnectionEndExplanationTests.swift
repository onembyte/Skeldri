import Foundation
import Testing

struct ConnectionEndExplanationTests {
    /// A Mac that hangs up before saying anything has turned the iPad away;
    /// with Skeldri that is almost always a version it cannot work with. Older
    /// Macs hang up without sending their reason at all.
    @Test func hangUpBeforeAnyAnswerMeansTheMacTurnedUsAway() {
        let tracker = ConnectionEndTracker()
        #expect(tracker.explanation(for: .closedByPeer) == .macTurnedAway)
    }

    @Test func hangUpAfterTheMacAnsweredMeansTheMacEndedTheSession() {
        var tracker = ConnectionEndTracker()
        tracker.received(.authorizationRequired)
        #expect(tracker.explanation(for: .closedByPeer) == .macEnded)
    }

    /// A newer Mac's message this iPad cannot read still proves the Mac answered.
    @Test func unknownMessageCountsAsAnAnswer() {
        var tracker = ConnectionEndTracker()
        tracker.receivedUnknownMessage()
        #expect(tracker.explanation(for: .closedByPeer) == .macEnded)
    }

    @Test func networkFailureIsAlwaysReportedAsLost() {
        var tracker = ConnectionEndTracker()
        #expect(tracker.explanation(for: .failed) == .networkLost)
        tracker.received(.authorizationRequired)
        #expect(tracker.explanation(for: .failed) == .networkLost)
    }

    /// When the Mac said why, the iPad already shows that reason; a second,
    /// vaguer message must not replace it.
    @Test func macThatGaveItsReasonNeedsNoFurtherExplanation() {
        var mismatch = ConnectionEndTracker()
        mismatch.received(.incompatibleVersion(expected: 7))
        #expect(mismatch.explanation(for: .closedByPeer) == .alreadyExplained)
        #expect(mismatch.explanation(for: .failed) == .alreadyExplained)

        var declined = ConnectionEndTracker()
        declined.received(.authorizationResult(approved: false))
        #expect(declined.explanation(for: .closedByPeer) == .alreadyExplained)
    }

    @Test func approvalIsNotAnExplanationForLaterLoss() {
        var tracker = ConnectionEndTracker()
        tracker.received(.authorizationResult(approved: true))
        #expect(tracker.explanation(for: .closedByPeer) == .macEnded)
    }

    @Test func resetStartsAFreshConnection() {
        var tracker = ConnectionEndTracker()
        tracker.received(.incompatibleVersion(expected: 7))
        tracker.reset()
        #expect(tracker.explanation(for: .closedByPeer) == .macTurnedAway)
    }

    @Test func messagesTellThePersonWhatToDo() throws {
        #expect(ConnectionEndExplanation.alreadyExplained.message == nil)
        let turnedAway = try #require(ConnectionEndExplanation.macTurnedAway.message)
        #expect(turnedAway.contains("Update Skeldri on both devices"))
        let ended = try #require(ConnectionEndExplanation.macEnded.message)
        #expect(ended.contains("still open on the Mac"))
        let lost = try #require(ConnectionEndExplanation.networkLost.message)
        #expect(lost.contains("same local network"))
        #expect(lost.contains("VPN"))
    }
}
