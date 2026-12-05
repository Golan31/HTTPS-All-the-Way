resource "random_id" "projects_suffix" {
  count       = 2
  byte_length = 4
}