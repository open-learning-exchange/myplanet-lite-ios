import SwiftUI
import UIKit
import PhotosUI
import Network
import Combine

func appLog(_ message: @autoclosure () -> String) {
    #if DEBUG
    print(message())
    #endif
}
