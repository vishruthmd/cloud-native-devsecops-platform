/** Shared API types. JSON uses camelCase, matching the FastAPI schemas. */

export const TASK_STATUSES = ['todo', 'in-progress', 'done'] as const

export type TaskStatus = (typeof TASK_STATUSES)[number]

export const STATUS_LABELS: Record<TaskStatus, string> = {
  todo: 'To do',
  'in-progress': 'In progress',
  done: 'Done',
}

export interface Task {
  id: string
  title: string
  description: string | null
  status: TaskStatus
  createdAt: string
  updatedAt: string
}

export interface TaskInput {
  title: string
  description?: string | null
  status?: TaskStatus
}

export interface TaskUpdate {
  title?: string
  description?: string | null
  status?: TaskStatus
}

export interface HealthCheck {
  name: string
  status: string
}

export interface Health {
  status: 'ok' | 'degraded' | string
  service: string
  version: string
  environment: string
  checks: HealthCheck[]
}
