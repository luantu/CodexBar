import CodexBarCore
#if canImport(CryptoKit)
import CryptoKit
#else
import Crypto
#endif
import Foundation

extension UsageStore {
    private static let codexResetCreditsAvailableFingerprintsKey = "codexResetCreditsAvailableFingerprints"
    private static let codexResetCreditsAvailableMaxFingerprints = 32
    private static let codexUsageStartedNotifyKeyPrefix = "codexUsageStartedNotifyKey-"

    static let codexResetCreditsAvailableIDPrefix = "codex-reset-credits-available"
    static let codexUsageStartedIDPrefix = "codex-usage-started"

    // MARK: - Reset Credits Available Notification

    func handleCodexResetCreditsAvailableNotification(snapshot: UsageSnapshot) {
        guard self.settings.codexResetCreditsNotificationEnabled,
              self.settings.showOptionalCreditsAndExtraUsage,
              let resetCredits = snapshot.codexResetCredits,
              resetCredits.availableCount > 0
        else {
            return
        }

        let availableCount = resetCredits.availableInventory(at: Date()).count
        guard availableCount > 0 else { return }

        let fingerprint = Self.codexResetCreditsInventoryFingerprint(resetCredits)
        var notifiedFingerprints = self.settings.userDefaults.stringArray(
            forKey: Self.codexResetCreditsAvailableFingerprintsKey) ?? []
        guard !notifiedFingerprints.contains(fingerprint) else { return }

        notifiedFingerprints.append(fingerprint)
        if notifiedFingerprints.count > Self.codexResetCreditsAvailableMaxFingerprints {
            notifiedFingerprints.removeFirst(
                notifiedFingerprints.count - Self.codexResetCreditsAvailableMaxFingerprints)
        }
        self.settings.userDefaults.set(
            notifiedFingerprints,
            forKey: Self.codexResetCreditsAvailableFingerprintsKey)

        let body = String(
            format: "%d rate-limit reset credit%@ available.",
            availableCount,
            availableCount == 1 ? "" : "s")
        AppNotifications.shared.post(
            idPrefix: Self.codexResetCreditsAvailableIDPrefix,
            title: "Codex Reset Credits",
            body: body)
    }

    private static func codexResetCreditsInventoryFingerprint(
        _ snapshot: CodexRateLimitResetCreditsSnapshot) -> String
    {
        let material = snapshot.credits.map { credit in
            "\(credit.id)\u{1f}\(credit.status.rawValue)"
        }.joined(separator: "\u{1e}")
        return SHA256.hash(data: Data(material.utf8))
            .map { String(format: "%02x", $0) }
            .joined()
    }

    // MARK: - Usage Started (0 → >0) Notification

    func handleCodexUsageStartedNotification(
        snapshot: UsageSnapshot,
        previousSnapshot: UsageSnapshot?)
    {
        guard self.settings.codexUsageStartedNotificationEnabled else { return }

        let currentUsedPercent = Self.codexSessionUsedPercent(snapshot: snapshot)
        guard currentUsedPercent > 0 else { return }

        let previousUsedPercent = previousSnapshot.flatMap {
            Self.codexSessionUsedPercent(snapshot: $0)
        } ?? 0
        guard previousUsedPercent == 0 else { return }

        let accountKey = snapshot.accountEmail(for: .codex) ?? "unknown"
        let notifyKey = Self.codexUsageStartedNotifyKeyPrefix + accountKey
        let currentResetBoundary = Self.codexSessionResetBoundary(snapshot: snapshot)

        if let storedBoundary = self.settings.userDefaults.string(forKey: notifyKey),
           storedBoundary == currentResetBoundary
        {
            return
        }

        self.settings.userDefaults.set(currentResetBoundary, forKey: notifyKey)

        AppNotifications.shared.post(
            idPrefix: Self.codexUsageStartedIDPrefix,
            title: "Codex Usage Started",
            body: "Session usage has begun (\(Int(currentUsedPercent))% used).")
    }

    private static func codexSessionUsedPercent(snapshot: UsageSnapshot) -> Double {
        if let primary = snapshot.primary {
            return primary.usedPercent
        }
        return 0
    }

    private static func codexSessionResetBoundary(snapshot: UsageSnapshot) -> String {
        if let resetsAt = snapshot.primary?.resetsAt {
            return String(resetsAt.timeIntervalSince1970)
        }
        if let updatedAt = snapshot.updatedAt as Date? {
            return "updated-\(updatedAt.timeIntervalSince1970)"
        }
        return "none"
    }
}
