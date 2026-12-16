# not_ade.awk: the processes that are not ade's (uid 1000), from lines of a uid then a program's name (`ps -o uid=,comm=`).
# A runc:[...] program is left out: docker's own start of a `docker exec` (the health check runs one every 10 s), which
# is root for a moment before it becomes the program the exec runs. Story PC25.
$1 != 1000 && $2 !~ /^runc:\[/
