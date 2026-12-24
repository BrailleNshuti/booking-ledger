-- MySQL / MariaDB only: store and read TIMESTAMP values as UTC so that
-- the seed times are never shifted by the server's time zone (DST gaps).
SET time_zone = '+00:00';
