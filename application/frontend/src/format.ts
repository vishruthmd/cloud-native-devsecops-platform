const dateFormatter = new Intl.DateTimeFormat(undefined, {
  dateStyle: 'medium',
  timeStyle: 'short',
})

export function formatDate(isoDate: string): string {
  const date = new Date(isoDate)
  return Number.isNaN(date.valueOf()) ? 'Unknown date' : dateFormatter.format(date)
}
