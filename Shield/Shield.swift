import UIKit
import ManagedSettings
import ManagedSettingsUI

final class BlockShield: ShieldConfigurationDataSource {
    private func appearance() -> ShieldConfiguration {
        let mint = UIColor(red: 0.66, green: 0.92, blue: 0.82, alpha: 1)
        let ink = UIColor(red: 0.105, green: 0.111, blue: 0.123, alpha: 1)
        let image = UIImage(named: "BlockLogo", in: Bundle(for: BlockShield.self), compatibleWith: nil)
        let logo = image.map { source in
            let area = CGRect(x: 0, y: 0, width: 92, height: 92)
            return UIGraphicsImageRenderer(size: area.size).image { _ in
                UIBezierPath(roundedRect: area, cornerRadius: 22).addClip()
                source.draw(in: area)
            }
        }
        return ShieldConfiguration(backgroundBlurStyle: nil, backgroundColor: ink, icon: logo,
            title: .init(text: "Blocked by Block", color: .white),
            subtitle: .init(text: "Scan your Block to end this session.", color: .lightGray),
            primaryButtonLabel: .init(text: "Close", color: ink), primaryButtonBackgroundColor: mint)
    }
    override func configuration(shielding application: Application) -> ShieldConfiguration { appearance() }
    override func configuration(shielding application: Application, in category: ActivityCategory) -> ShieldConfiguration { appearance() }
    override func configuration(shielding webDomain: WebDomain) -> ShieldConfiguration { appearance() }
    override func configuration(shielding webDomain: WebDomain, in category: ActivityCategory) -> ShieldConfiguration { appearance() }
}
