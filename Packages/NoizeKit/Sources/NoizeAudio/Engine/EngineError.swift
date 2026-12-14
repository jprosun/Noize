import Foundation

/// Lỗi `NoizeAudioEngine` ném cho AppModel (docs/03 mục 19).
public enum EngineError: Error, Equatable, Sendable {
    case notPrepared
    case graphBuildFailed
    case sessionActivationFailed(OSStatus)
    case engineStartFailed(OSStatus)
    case unsupportedAudioFile
    case audioFileTooShort
    case audioFileTooLong
}
