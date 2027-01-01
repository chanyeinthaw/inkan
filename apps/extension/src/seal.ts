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
      d: 'M512 200A252 252 0 0 0 512 704M512 392H267.25M512 512H267.25M512 320A252 252 0 0 1 512 824M512 512H756.75M512 632H756.75',
    },
  ],
} as const
