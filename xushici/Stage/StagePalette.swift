//
//  StagePalette.swift
//  xushici
//
//  Night-shrine colors shared by the helmet UI and the courtyard.
//

import SwiftUI
import UIKit

enum StagePalette {
    static let night = UIColor(red: 0.055, green: 0.05, blue: 0.09, alpha: 1)
    static let ground = UIColor(red: 0.17, green: 0.10, blue: 0.085, alpha: 1)
    static let groundRim = UIColor(red: 0.34, green: 0.23, blue: 0.16, alpha: 1)
    static let paper = UIColor(red: 0.93, green: 0.88, blue: 0.78, alpha: 1)
    static let ink = UIColor(red: 0.13, green: 0.11, blue: 0.10, alpha: 1)
    static let seal = UIColor(red: 0.74, green: 0.20, blue: 0.16, alpha: 1)
    static let vermilion = UIColor(red: 0.68, green: 0.15, blue: 0.12, alpha: 1)
    static let lantern = UIColor(red: 1.0, green: 0.73, blue: 0.40, alpha: 1)
    static let moon = UIColor(red: 0.96, green: 0.93, blue: 0.84, alpha: 1)
    static let blue = UIColor(red: 0.36, green: 0.64, blue: 1.0, alpha: 1)
    static let redOrb = UIColor(red: 0.95, green: 0.27, blue: 0.22, alpha: 1)
    static let purple = UIColor(red: 0.62, green: 0.34, blue: 0.98, alpha: 1)
    static let white = UIColor(red: 0.98, green: 0.97, blue: 0.94, alpha: 1)
    static let rift = UIColor(red: 0.12, green: 0.05, blue: 0.18, alpha: 1)
    static let dust = UIColor(red: 0.86, green: 0.78, blue: 0.64, alpha: 1)

    static var paperColor: Color { Color(paper) }
    static var inkColor: Color { Color(ink) }
    static var sealColor: Color { Color(seal) }
    static var blueColor: Color { Color(blue) }
    static var redColor: Color { Color(redOrb) }
    static var purpleColor: Color { Color(purple) }
    static var nightColor: Color { Color(night) }

    static func color(for skill: StageSkill) -> Color {
        switch skill {
        case .heavenSlash: paperColor
        case .blueOrb: blueColor
        case .redOrb: redColor
        case .purpleOrb: purpleColor
        }
    }

    static func uiColor(for skill: StageSkill) -> UIColor {
        switch skill {
        case .heavenSlash: white
        case .blueOrb: blue
        case .redOrb: redOrb
        case .purpleOrb: purple
        }
    }
}
