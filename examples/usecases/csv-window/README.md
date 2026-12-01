# CSV Report

A window that sums a CSV file of a bank: the spending of each category as bars, and the sums by month in a table. Drop a CSV file on the window, or give its path.

```sh
ztk run sample/bank.csv
```

`ztk run` starts the project of this folder with the capabilities of `ztcl.project`: `file`, `channels`, and `clock`. `ztk csv-window.tcl sample/bank.csv` does the same with the defaults of ztk. The page [Dashboards and small tools](https://beetlebug.org/ztk/usecases/dashboards/) explains the code.
