const Travel = require('./travel')
const drive = new Travel('Drive')

// Each row represents a change of input. The live Mac repeats the current state.
const frames = [
  [0, 0, '-', 'Ready'],
  [100, 1, '-', 'Switch down'],
  [200, 0, '-', 'Release to drive'],
  [500, 2, '-', 'Turn right'],
  [800, 1, '-', 'Hold left'],
  [1200, 0, 'C', 'Stop at 110%'],
  [1450, 0, 'R', 'Select reverse'],
  [1700, 4, '-', 'Tracking lost']
]
const keys = ['W', 'S', 'A', 'D', 'Shift', 'Space', 'Aim']
console.table(frames.map(([ms, bits, event, input]) => {
  const [mask] = drive.update(bits, event, ms)
  const held = keys.filter((_, n) => mask & (1 << n))
  return { ms, input, status: drive.status, held: held.join(' + ') || 'none' }
}))
