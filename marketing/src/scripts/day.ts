import { find } from './motion'

const line = find('cache', HTMLElement)
const range = find('revoke-at', HTMLInputElement)
const text = find('revoke-text', HTMLOutputElement)
const band = line.querySelector<HTMLElement>('.band')
const start = Number(line.dataset.start)
const hours = Number(line.dataset.hours)

const clock = (hour: number) =>
  `${Math.floor(hour)}:${String(Math.round((hour % 1) * 60)).padStart(2, '0')}`

range.addEventListener('input', () => {
  const end = range.valueAsNumber
  const left = `${((end - start) / hours) * 100}%`
  band?.style.setProperty('--end', left)
  text.style.left = left
  text.textContent = `${end < Number(range.max) ? 'Revoked' : 'Ends'} ${clock(end)}`
  range.setAttribute('aria-valuetext', text.textContent)
  for (const read of line.querySelectorAll<HTMLElement>('[data-at]'))
    read.classList.toggle('asks', Number(read.dataset.at) > end)
})
