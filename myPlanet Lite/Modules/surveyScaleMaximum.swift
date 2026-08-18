import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

func surveyScaleMaximum(_ scaleMax: Int?) -> Int {
    guard let scaleMax, scaleMax > 0 else { return 9 }
    return scaleMax
}
