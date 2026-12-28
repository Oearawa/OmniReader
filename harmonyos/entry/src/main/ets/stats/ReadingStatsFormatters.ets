export function formatReadingDuration(sec: number): string {
  if (sec <= 0) {
    return '0 分钟';
  }
  if (sec < 60) {
    return `${sec} 秒`;
  }
  const totalMinutes = Math.floor(sec / 60);
  if (totalMinutes < 60) {
    return `${totalMinutes} 分钟`;
  }
  const hours = Math.floor(totalMinutes / 60);
  const remMinutes = totalMinutes % 60;
  return remMinutes === 0 ? `${hours} 小时` : `${hours} 小时 ${remMinutes} 分钟`;
}
