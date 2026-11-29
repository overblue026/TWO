String messageTime(DateTime sent, DateTime now) {
  final local = sent.toLocal();
  final today = now.toLocal();
  String two(int n) => n.toString().padLeft(2, '0');
  final time = '${two(local.hour)}:${two(local.minute)}';
  if (local.year == today.year &&
      local.month == today.month &&
      local.day == today.day) {
    return time;
  }
  final date = '${two(local.month)}-${two(local.day)} $time';
  return local.year == today.year ? date : '${local.year}-$date';
}
