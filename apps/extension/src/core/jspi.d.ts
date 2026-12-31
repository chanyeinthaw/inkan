/** JavaScript Promise Integration, which Chrome has since version 137. */
declare namespace WebAssembly {
  /** An import that the module waits for. */
  const Suspending: new (
    run: (...values: ReadonlyArray<number>) => Promise<number>,
  ) => ImportValue & object
  /** An export that answers once what it waits for is there. */
  const promising: (run: Function) => () => Promise<void>
}
