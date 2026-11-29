interface Props {
  label?: string
}

export function AsciiDivider({ label }: Props) {
  const clean = label?.replace(/^[+\-\s—·]+|[+\-\s—·]+$/g, '').trim()
  if (!clean) {
    return <hr style={{ border: 0, height: 1, background: 'var(--border)', margin: '4px 0' }} />
  }
  return (
    <div
      className="flex items-center gap-3 w-full"
      style={{
        color: 'var(--text-mute)',
        fontSize: 12,
        fontWeight: 600,
        letterSpacing: '-0.005em',
      }}
    >
      <span>{clean}</span>
      <span aria-hidden style={{ flex: 1, height: 1, background: 'var(--border)' }} />
    </div>
  )
}
