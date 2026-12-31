import { settle } from './motion'

let open: { row: HTMLButtonElement; sealed: string } | undefined

const valueOf = (row: HTMLButtonElement) => row.querySelector<HTMLElement>('.row-value')

function close() {
  if (!open) return
  const value = valueOf(open.row)
  if (value) settle(value, open.sealed, 350)
  open.row.classList.remove('is-open')
  open = undefined
}

for (const row of document.querySelectorAll<HTMLButtonElement>('#rows button')) {
  row.addEventListener('click', () => {
    const wasOpen = open?.row === row
    close()
    const value = valueOf(row)
    if (wasOpen || !value) return
    open = { row, sealed: value.textContent }
    row.classList.add('is-open')
    settle(value, row.dataset.open ?? '', 500)
  })
}
