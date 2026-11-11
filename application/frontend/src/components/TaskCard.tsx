import { useState } from 'react'
import type { FormEvent } from 'react'
import { formatDate } from '../format'
import type { Task, TaskStatus, TaskUpdate } from '../types'
import { STATUS_LABELS, TASK_STATUSES } from '../types'

interface TaskCardProps {
  task: Task
  busy: boolean
  onUpdate: (id: string, patch: TaskUpdate) => Promise<boolean>
  onDelete: (id: string) => Promise<boolean>
}

export default function TaskCard({ task, busy, onUpdate, onDelete }: TaskCardProps) {
  const [editing, setEditing] = useState(false)
  const [title, setTitle] = useState(task.title)
  const [description, setDescription] = useState(task.description ?? '')
  const [confirmingDelete, setConfirmingDelete] = useState(false)

  function startEditing() {
    setTitle(task.title)
    setDescription(task.description ?? '')
    setEditing(true)
    setConfirmingDelete(false)
  }

  async function handleSave(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    const trimmedTitle = title.trim()
    if (!trimmedTitle || busy) {
      return
    }

    const updated = await onUpdate(task.id, {
      title: trimmedTitle,
      description: description.trim() || null,
    })
    if (updated) {
      setEditing(false)
    }
  }

  async function handleDelete() {
    await onDelete(task.id)
    setConfirmingDelete(false)
  }

  return (
    <article className={`task-card task-${task.status}${busy ? ' is-busy' : ''}`} aria-busy={busy}>
      {editing ? (
        <form className="task-edit" onSubmit={handleSave}>
          <div className="field">
            <label htmlFor={`edit-title-${task.id}`}>Title</label>
            <input
              id={`edit-title-${task.id}`}
              value={title}
              onChange={(event) => setTitle(event.target.value)}
              maxLength={200}
              required
            />
          </div>
          <div className="field">
            <label htmlFor={`edit-description-${task.id}`}>Description</label>
            <textarea
              id={`edit-description-${task.id}`}
              value={description}
              onChange={(event) => setDescription(event.target.value)}
              rows={2}
              maxLength={2000}
            />
          </div>
          <div className="task-actions">
            <button className="button button-primary" type="submit" disabled={busy}>
              Save
            </button>
            <button
              className="button button-ghost"
              type="button"
              onClick={() => setEditing(false)}
              disabled={busy}
            >
              Cancel
            </button>
          </div>
        </form>
      ) : (
        <>
          <div className="task-main">
            <div className="task-title-row">
              <h3>{task.title}</h3>
              <span className={`status status-${task.status}`}>{STATUS_LABELS[task.status]}</span>
            </div>
            {task.description ? (
              <p className="task-description">{task.description}</p>
            ) : (
              <p className="task-description task-description-empty">No description</p>
            )}
            <p className="task-meta">
              Created {formatDate(task.createdAt)} · Updated {formatDate(task.updatedAt)}
            </p>
          </div>

          <div className="task-controls">
            <label className="sr-only" htmlFor={`status-${task.id}`}>
              Status for {task.title}
            </label>
            <select
              id={`status-${task.id}`}
              className="select"
              value={task.status}
              disabled={busy}
              onChange={(event) =>
                void onUpdate(task.id, { status: event.target.value as TaskStatus })
              }
            >
              {TASK_STATUSES.map((value) => (
                <option key={value} value={value}>
                  {STATUS_LABELS[value]}
                </option>
              ))}
            </select>

            {confirmingDelete ? (
              <>
                <span className="confirm-text">Delete this task?</span>
                <button
                  className="button button-danger"
                  type="button"
                  onClick={() => void handleDelete()}
                  disabled={busy}
                >
                  Yes, delete
                </button>
                <button
                  className="button button-ghost"
                  type="button"
                  onClick={() => setConfirmingDelete(false)}
                  disabled={busy}
                >
                  Keep
                </button>
              </>
            ) : (
              <>
                <button
                  className="button button-ghost"
                  type="button"
                  onClick={startEditing}
                  disabled={busy}
                >
                  Edit
                </button>
                <button
                  className="button button-danger-ghost"
                  type="button"
                  onClick={() => setConfirmingDelete(true)}
                  disabled={busy}
                >
                  Delete
                </button>
              </>
            )}
            {busy && <span className="busy-label">Saving…</span>}
          </div>
        </>
      )}
    </article>
  )
}
