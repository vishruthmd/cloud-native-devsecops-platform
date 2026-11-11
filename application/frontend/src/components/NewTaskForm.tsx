import { useState } from 'react'
import type { FormEvent } from 'react'
import type { TaskInput, TaskStatus } from '../types'
import { STATUS_LABELS, TASK_STATUSES } from '../types'

interface NewTaskFormProps {
  onCreate: (input: TaskInput) => Promise<boolean>
  submitting: boolean
}

export default function NewTaskForm({ onCreate, submitting }: NewTaskFormProps) {
  const [title, setTitle] = useState('')
  const [description, setDescription] = useState('')
  const [status, setStatus] = useState<TaskStatus>('todo')

  const canSubmit = title.trim().length > 0 && !submitting

  async function handleSubmit(event: FormEvent<HTMLFormElement>) {
    event.preventDefault()
    if (!canSubmit) {
      return
    }

    const created = await onCreate({
      title: title.trim(),
      description: description.trim() || null,
      status,
    })

    if (created) {
      setTitle('')
      setDescription('')
      setStatus('todo')
    }
  }

  return (
    <form className="panel new-task" onSubmit={handleSubmit}>
      <h2>Add a task</h2>
      <div className="field">
        <label htmlFor="new-task-title">Title</label>
        <input
          id="new-task-title"
          value={title}
          onChange={(event) => setTitle(event.target.value)}
          placeholder="What needs to be done?"
          maxLength={200}
          required
          autoComplete="off"
        />
      </div>
      <div className="field">
        <label htmlFor="new-task-description">Description (optional)</label>
        <textarea
          id="new-task-description"
          value={description}
          onChange={(event) => setDescription(event.target.value)}
          placeholder="Add context, acceptance criteria, or a link."
          rows={2}
          maxLength={2000}
        />
      </div>
      <div className="new-task-footer">
        <div className="field field-inline">
          <label htmlFor="new-task-status">Status</label>
          <select
            id="new-task-status"
            value={status}
            onChange={(event) => setStatus(event.target.value as TaskStatus)}
          >
            {TASK_STATUSES.map((value) => (
              <option key={value} value={value}>
                {STATUS_LABELS[value]}
              </option>
            ))}
          </select>
        </div>
        <button className="button button-primary" type="submit" disabled={!canSubmit}>
          {submitting ? 'Adding…' : 'Add task'}
        </button>
      </div>
    </form>
  )
}
