/** The app's icon as shapes, from `icons/app/icon.svg`: a page must not learn of files of the extension. */
export const SEAL = {
  box: '0 0 1024 1024',
  shapes: [
    { fill: '#F8F7F4', d: 'M0 0H512V1024H0Z' },
    { fill: '#101011', d: 'M512 0H1024V1024H512Z' },
    {
      fill: 'none',
      stroke: '#E5391C',
      'stroke-width': '56',
      d: 'M512 200A234 234 0 0 0 512 668M512 356H291.4M512 512H291.4M512 356A234 234 0 0 1 512 824M512 512H732.6M512 668H732.6',
    },
  ],
} as const
