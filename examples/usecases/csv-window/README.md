# CSV Report

A window that sums a CSV file of a bank: the spending of each category as bars, and the sums by month in a table. Drop a CSV file on the window, or give its path.

```sh
ztk csv-window.tcl sample/bank.csv
```

ztk has the capabilities that it needs by default: `file`, `channels`, and `clock` (`ztcl.project`). The page [Dashboards and small tools](https://beetlebug.org/ztk/usecases/dashboards/) explains the code.
