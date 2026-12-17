//
//  LinkOpener+Live.swift
//  AdaptyRecipes-SwiftUI
//

import SafariServices
import UIKit

extension LinkOpener {
    /// Opens an in-app link over whatever is on screen, the open flow included.
    static let live = LinkOpener(
        inApp: { url in
            guard let top = UIApplication.shared.topViewController else {
                UIApplication.shared.open(url)
                return
            }
            top.present(SFSafariViewController(url: url), animated: true)
        },
        external: { UIApplication.shared.open($0) }
    )
}

private extension UIApplication {
    var topViewController: UIViewController? {
        let window = connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
            .first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
}
