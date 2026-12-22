//  InfoSheetViewController.swift
//  Graviton – Info-Sheet mit animiertem Sonnensystem (von unten schiebbar)

import UIKit
import SpriteKit

class InfoSheetViewController: UIViewController {

    // The glow overlay sits on top of everything else and is pointer-transparent.
    private let glowOverlay = UIView()
    // Holds all text, so the imprint stays readable in landscape.
    private let scrollView = UIScrollView()

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        setupSpriteKitView()
        setupGlowBorder()   // directly above SKView, behind title and badge
        setupScrollView()
        setupTitleLabel()
        setupVersionLabel()
        setupImprintLabel()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        glowOverlay.frame = view.bounds
        updateGlowPath()
    }

    private func updateGlowPath() {
        let r = view.layer.cornerRadius > 0 ? view.layer.cornerRadius : 24
        glowOverlay.layer.cornerRadius = r
        glowOverlay.layer.shadowPath = UIBezierPath(
            roundedRect: view.bounds, cornerRadius: r
        ).cgPath

        // Gradient mask: opaque at top and bottom edges, transparent in the
        // centre — so the border "frays" and fades out towards the middle.
        let grad = glowOverlay.layer.mask as? CAGradientLayer ?? CAGradientLayer()
        grad.frame = view.bounds
        grad.colors = [
            UIColor.white.cgColor,          // top   – fully visible
            UIColor.clear.cgColor,          // centre – invisible
            UIColor.clear.cgColor,          // centre – invisible
            UIColor.white.cgColor,          // bottom – fully visible
        ]
        grad.locations = [0, 0.35, 0.65, 1.0]
        grad.startPoint = CGPoint(x: 0.5, y: 0)
        grad.endPoint   = CGPoint(x: 0.5, y: 1)
        glowOverlay.layer.mask = grad
    }

    override var prefersStatusBarHidden: Bool { true }

    // MARK: - Setup

    private func setupGlowBorder() {
        // Transparent overlay on top of the SKView so the glow is never occluded.
        // clipsToBounds = false lets the shadow spread outside the bounds.
        // Subtle warm tint in the ring strip; transparent centre = planets show through
        glowOverlay.backgroundColor = UIColor(red: 1.0, green: 0.45, blue: 0.02, alpha: 0.08)
        glowOverlay.isUserInteractionEnabled = false
        glowOverlay.clipsToBounds = false

        // Visible border line
        glowOverlay.layer.borderColor = UIColor(red: 1.0, green: 0.60, blue: 0.05, alpha: 0.55).cgColor
        glowOverlay.layer.borderWidth = 1.0

        // Inward glow via layer shadow (offset zero = even halo)
        glowOverlay.layer.shadowColor  = UIColor(red: 1.0, green: 0.50, blue: 0.02, alpha: 1.0).cgColor
        glowOverlay.layer.shadowOffset = .zero
        glowOverlay.layer.shadowRadius = 8
        glowOverlay.layer.shadowOpacity = 0.65

        view.addSubview(glowOverlay)

        // Gentle pulse on the shadow opacity
        let pulse = CABasicAnimation(keyPath: "shadowOpacity")
        pulse.fromValue  = 0.45
        pulse.toValue    = 0.95
        pulse.duration   = 1.8
        pulse.autoreverses   = true
        pulse.repeatCount    = .infinity
        pulse.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        glowOverlay.layer.add(pulse, forKey: "glowPulse")
    }

    private func setupSpriteKitView() {
        let skView = GravitySKView(frame: view.bounds)
        skView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        skView.backgroundColor = .black
        skView.allowsTransparency = false
        view.addSubview(skView)

        let scene = SplashScene(size: view.bounds.size)
        scene.scaleMode = .aspectFill
        skView.presentScene(scene)
    }

    private func setupScrollView() {
        scrollView.indicatorStyle = .white
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.contentLayoutGuide.widthAnchor.constraint(equalTo: scrollView.frameLayoutGuide.widthAnchor)
        ])
    }

    private func setupTitleLabel() {
        let label = UILabel()
        label.text = "By-Pass"
        label.textAlignment = .center
        label.textColor = .white
        if let rounded = UIFont(name: "SF Pro Rounded", size: 72) {
            label.font = rounded
        } else {
            label.font = UIFont.systemFont(ofSize: 72, weight: .thin)
        }
        label.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(label)

        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerXAnchor),
            label.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 48)
        ])
    }

    private func setupVersionLabel() {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
        let build   = buildNumber()

        let label = UILabel()
        label.text = "\(version) (\(build))"
        label.textAlignment = .center
        label.textColor = UIColor(white: 1.0, alpha: 0.45)
        label.font = UIFont.systemFont(ofSize: 13, weight: .regular)
        label.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(label)

        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerXAnchor),
            label.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 142)
        ])
    }

    private func setupImprintLabel() {
        let label = UILabel()
        label.numberOfLines = 0
        label.textAlignment = .center
        label.attributedText = imprintText()
        label.translatesAutoresizingMaskIntoConstraints = false
        scrollView.addSubview(label)

        NSLayoutConstraint.activate([
            label.centerXAnchor.constraint(equalTo: scrollView.contentLayoutGuide.centerXAnchor),
            label.leadingAnchor.constraint(greaterThanOrEqualTo: scrollView.contentLayoutGuide.leadingAnchor, constant: 32),
            label.trailingAnchor.constraint(lessThanOrEqualTo: scrollView.contentLayoutGuide.trailingAnchor, constant: -32),
            label.topAnchor.constraint(equalTo: scrollView.contentLayoutGuide.topAnchor, constant: 178),
            label.bottomAnchor.constraint(equalTo: scrollView.contentLayoutGuide.bottomAnchor, constant: -32)
        ])
    }

    private func buildNumber() -> String {
        return Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? ""
    }

    private func imprintText() -> NSAttributedString {
        let heading = { (text: String) -> NSAttributedString in
            NSAttributedString(string: text + "\n", attributes: [
                .font: UIFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: UIColor(white: 1.0, alpha: 0.95)
            ])
        }
        let body = { (text: String) -> NSAttributedString in
            NSAttributedString(string: text + "\n", attributes: [
                .font: UIFont.systemFont(ofSize: 13, weight: .regular),
                .foregroundColor: UIColor(white: 0.75, alpha: 1.0)
            ])
        }
        let spacer = NSAttributedString(string: "\n", attributes: [
            .font: UIFont.systemFont(ofSize: 6)
        ])

        let result = NSMutableAttributedString()
        result.append(body(String(localized: "by")))
        result.append(spacer)
        result.append(NSAttributedString(string: "Appnö GmbH\n", attributes: [
            .font: UIFont.systemFont(ofSize: 13, weight: .bold),
            .foregroundColor: UIColor(white: 0.75, alpha: 1.0)
        ]))
        result.append(body(String(localized: "Erkrather Str. 401\n40231 Düsseldorf, Germany")))
        result.append(spacer)
        result.append(heading(String(localized: "Managing Director:")))
        result.append(body("Klaus Rodewig"))
        result.append(spacer)
        result.append(heading(String(localized: "Contact:")))
        result.append(body("info@appnoe.de"))
        result.append(spacer)
        result.append(heading(String(localized: "Commercial Register:")))
        result.append(body(String(localized: "Amtsgericht Düsseldorf\nHRB 74943")))
        result.append(spacer)
        result.append(heading(String(localized: "Tax Information:")))
        result.append(body(String(localized: "Tax Office Düsseldorf-Süd\nTax No. 122/5703/5885\nVAT ID: DE308226646")))
        result.append(spacer)
        result.append(spacer)
        result.append(NSAttributedString(string: String(localized: "Privacy Policy:\nThis app does not collect any data."), attributes: [
            .font: UIFont.systemFont(ofSize: 13, weight: .bold),
            .foregroundColor: UIColor(white: 0.95, alpha: 1.0)
        ]))

        // Centre-align the whole paragraph
        let style = NSMutableParagraphStyle()
        style.alignment = .center
        style.lineSpacing = 2
        result.addAttribute(.paragraphStyle, value: style,
                            range: NSRange(location: 0, length: result.length))
        return result
    }

}
