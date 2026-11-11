import { useCallback, useEffect, useMemo, useState } from 'react'
import { api, errorMessage } from './api'
import HealthBadge from './components/HealthBadge'
import NewTaskForm from './components/NewTaskForm'
import TaskCard from './components/TaskCard'
import type { Health, Task, TaskInput, TaskStatus, TaskUpdate } from './types'
import { STATUS_LABELS, TASK_STATUSES } from './types'
import './styles.css'

type Filter = 'all' | TaskStatus

const FILTERS: Filter[] = ['all', ...TASK_STATUSES]

export default function App() {
  const [tasks, setTasks] = useState<Task[]>([])
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState<string | null>(null)
  const [filter, setFilter] = useState<Filter>('all')
  const [creating, setCreating] = useState(false)
  const [busyTaskIds, setBusyTaskIds] = useState<ReadonlySet<string>>(new Set())
  const [health, setHealth] = useState<Health | null>(null)
  const [healthUnavailable, setHealthUnavailable] = useState(false)

  const loadTasks = useCallback(async () => {
    setLoading(true)
    setError(null)
    try {
      setTasks(await api.listTasks())
    } catch (err) {
      setError(errorMessage(err))
    } finally {
      setLoading(false)
    }
  }, [])

  useEffect(() => {
    let active = true

    async function loadInitialTasks() {
      try {
        const tasksFromApi = await api.listTasks()
        if (active) {
          setTasks(tasksFromApi)
        }
      } catch (err) {
        if (active) {
          setError(errorMessage(err))
        }
      } finally {
        if (active) {
          setLoading(false)
        }
      }
    }

    void loadInitialTasks()
    return () => {
      active = false
    }
  }, [])

  useEffect(() => {
    let active = true

    async function checkHealth() {
      try {
        const result = await api.health()
        if (active) {
          setHealth(result)
          setHealthUnavailable(false)
        }
      } catch {
        if (active) {
          setHealth(null)
          setHealthUnavailable(true)
        }
      }
    }

    void checkHealth()
    const interval = window.setInterval(() => void checkHealth(), 30_000)

    return () => {
      active = false
      window.clearInterval(interval)
    }
  }, [])

  function setTaskBusy(id: string, busy: boolean) {
    setBusyTaskIds((previous) => {
      const next = new Set(previous)
      if (busy) {
        next.add(id)
      } else {
        next.delete(id)
      }
      return next
    })
  }

  async function handleCreate(input: TaskInput): Promise<boolean> {
    setCreating(true)
    setError(null)
    try {
      const created = await api.createTask(input)
      setTasks((previous) => [created, ...previous])
      return true
    } catch (err) {
      setError(errorMessage(err))
      return false
    } finally {
      setCreating(false)
    }
  }

  async function handleUpdate(id: string, patch: TaskUpdate): Promise<boolean> {
    setTaskBusy(id, true)
    setError(null)
    try {
      const updated = await api.updateTask(id, patch)
      setTasks((previous) => previous.map((task) => (task.id === id ? updated : task)))
      return true
    } catch (err) {
      setError(errorMessage(err))
      return false
    } finally {
      setTaskBusy(id, false)
    }
  }

  async function handleDelete(id: string): Promise<boolean> {
    setTaskBusy(id, true)
    setError(null)
    try {
      await api.deleteTask(id)
      setTasks((previous) => previous.filter((task) => task.id !== id))
      return true
    } catch (err) {
      setError(errorMessage(err))
      return false
    } finally {
      setTaskBusy(id, false)
    }
  }

  const counts = useMemo(() => {
    const result: Record<Filter, number> = { all: tasks.length, todo: 0, 'in-progress': 0, done: 0 }
    for (const task of tasks) {
      result[task.status] += 1
    }
    return result
  }, [tasks])

  const visibleTasks = useMemo(
    () => (filter === 'all' ? tasks : tasks.filter((task) => task.status === filter)),
    [filter, tasks],
  )

  return (
    <div className="app">
      <header className="app-header">
        <div className="brand">
          <span className="brand-mark" aria-hidden="true">
            ✓
          </span>
          <div>
            <h1>DevOps Task Board</h1>
            <p className="subtitle">A small workload with a full delivery pipeline.</p>
          </div>
        </div>
        <HealthBadge health={health} unavailable={healthUnavailable} />
      </header>

      <main>
        <NewTaskForm onCreate={handleCreate} submitting={creating} />

        {error !== null && (
          <div className="alert" role="alert">
            <div>
              <strong>Something went wrong.</strong>
              <p>{error}</p>
            </div>
            <button
              className="button button-ghost"
              type="button"
              onClick={() => void loadTasks()}
            >
              Retry
            </button>
          </div>
        )}

        <section aria-labelledby="tasks-heading">
          <div className="list-header">
            <h2 id="tasks-heading">Tasks</h2>
            <div className="filters" role="group" aria-label="Filter tasks by status">
              {FILTERS.map((value) => (
                <button
                  key={value}
                  type="button"
                  className={`filter${filter === value ? ' is-active' : ''}`}
                  aria-pressed={filter === value}
                  onClick={() => setFilter(value)}
                >
                  {value === 'all' ? 'All' : STATUS_LABELS[value]}
                  <span className="count">{counts[value]}</span>
                </button>
              ))}
            </div>
          </div>

          {loading ? (
            <div className="skeletons" aria-label="Loading tasks" role="status">
              <div className="skeleton" />
              <div className="skeleton" />
              <div className="skeleton" />
            </div>
          ) : visibleTasks.length === 0 ? (
            <div className="empty">
              <p>{filter === 'all' ? 'No tasks yet.' : `No ${STATUS_LABELS[filter].toLowerCase()} tasks.`}</p>
              <span>
                {filter === 'all'
                  ? 'Add one above to get started.'
                  : 'Change the filter or move a task into this column.'}
              </span>
            </div>
          ) : (
            <ul className="task-list">
              {visibleTasks.map((task) => (
                <li key={task.id}>
                  <TaskCard
                    task={task}
                    busy={busyTaskIds.has(task.id)}
                    onUpdate={handleUpdate}
                    onDelete={handleDelete}
                  />
                </li>
              ))}
            </ul>
          )}
        </section>
      </main>

      <footer className="app-footer">
        <span>React · FastAPI · PostgreSQL</span>
        <span>Built for the Cloud-Native DevSecOps Delivery Platform</span>
      </footer>
    </div>
  )
}
