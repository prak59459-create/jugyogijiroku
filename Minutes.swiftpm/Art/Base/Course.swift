import SwiftUI

/// 授業の中の、印を付けた所
public struct LessonPoint: Identifiable, Equatable, Sendable {
    public var id: Int
    /// Mark.Kind の名前
    public var name: String
    /// 授業のどこか（0 から 1）
    public var place: Double

    public init(id: Int, name: String, place: Double) {
        self.id = id
        self.name = name
        self.place = place
    }
}

/// 授業のどこまで来たかと、付けた印。時計や路線に描く。
public struct LessonCourse: Equatable, Sendable {
    /// 時間割にない時は nil
    public var progress: Double?
    public var points: [LessonPoint]
    /// 科目の名前と、授業の長さ（分）
    public var title: String
    public var minutes: Int

    public init(progress: Double? = nil, points: [LessonPoint] = [], title: String = "", minutes: Int = 50) {
        self.progress = progress
        self.points = points
        self.title = title
        self.minutes = minutes
    }
}

private struct CourseKey: EnvironmentKey {
    static let defaultValue = LessonCourse()
}

extension EnvironmentValues {
    public var lookCourse: LessonCourse {
        get { self[CourseKey.self] }
        set { self[CourseKey.self] = newValue }
    }
}
