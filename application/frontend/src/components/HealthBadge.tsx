import type { Health } from '../types'

interface HealthBadgeProps {
  health: Health | null
  unavailable: boolean
}

type BadgeState = 'checking' | 'online' | 'degraded' | 'offline'

const LABELS: Record<BadgeState, string> = {
  checking: 'Checking API…',
  online: 'API online',
  degraded: 'API degraded',
  offline: 'API offline',
}

export default function HealthBadge({ health, unavailable }: HealthBadgeProps) {
  const state: BadgeState = unavailable
    ? 'offline'
    : health === null
      ? 'checking'
      : health.status === 'ok'
        ? 'online'
        : 'degraded'

  const checks = health?.checks.map((check) => `${check.name}: ${check.status}`).join(', ')
  const title = health
    ? `${health.service} v${health.version} (${health.environment})${checks ? ` — ${checks}` : ''}`
    : 'Backend health status'

  return (
    <span className={`health health-${state}`} title={title}>
      <span className="health-dot" aria-hidden="true" />
      {LABELS[state]}
    </span>
  )
}
