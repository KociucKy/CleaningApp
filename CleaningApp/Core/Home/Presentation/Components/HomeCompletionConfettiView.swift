import SwiftUI

// MARK: - HomeCompletionConfettiView

@MainActor
struct HomeCompletionConfettiView: View {
    // MARK: - Types

    @MainActor
    private struct Particle {
        let color: Color
        let width: CGFloat
        let height: CGFloat
        let horizontalSpeed: CGFloat
        let lift: CGFloat
        let turns: Double
        let delay: CGFloat
    }

    // MARK: - Properties

    let trigger: Int

    private static let particles: [Particle] = {
        let colors: [Color] = [.pink, .orange, .yellow, .mint, .cyan, .purple]
        return (0 ..< 144).map { index in
            Particle(
                color: colors[index % colors.count],
                width: .random(in: 4 ... 9),
                height: .random(in: 4 ... 12),
                horizontalSpeed: .random(in: -0.95 ... 0.95),
                lift: .random(in: 0.45 ... 1.8),
                turns: .random(in: -3 ... 3),
                delay: .random(in: 0 ... 0.12)
            )
        }
    }()

    // MARK: - Body

    var body: some View {
        KeyframeAnimator(initialValue: 1.0, trigger: trigger) { progress in
            Canvas { context, size in
                drawParticles(in: context, size: size, progress: progress)
            }
        } keyframes: { _ in
            MoveKeyframe(0.0)
            LinearKeyframe(1.0, duration: 1.6)
        }
    }

    // MARK: - Methods

    private func drawParticles(in context: GraphicsContext, size: CGSize, progress: Double) {
        guard progress < 1 else { return }

        for particle in Self.particles {
            let time = (CGFloat(progress) - particle.delay) / (1 - particle.delay)
            guard time > 0 else { continue }

            let horizontalPosition = size.width * (0.5 + particle.horizontalSpeed * time)
            let verticalPosition = size.height * (0.44 - particle.lift * time + 1.65 * time * time)
            let rotation = Angle.degrees(Double(time) * particle.turns * 360)
            let width = particle.width * (0.25 + 0.75 * abs(cos(rotation.radians / 2)))
            let rect = CGRect(x: -width / 2, y: -particle.height / 2, width: width, height: particle.height)

            var particleContext = context
            particleContext.opacity = Double(min(1, time * 25, (1 - time) * 4))
            particleContext.translateBy(x: horizontalPosition, y: verticalPosition)
            particleContext.rotate(by: rotation)
            particleContext.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(particle.color))
        }
    }
}
