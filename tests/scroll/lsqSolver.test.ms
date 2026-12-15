// Flutter's lsq_solver_test.dart (@f101991), its fit cases.
import { PolynomialFit, solveLeastSquares } from "../../src/scroll/lsqSolver";

function approx(value: float64, expectation: float64): boolean { return Math.abs(value - expectation) < 1e-6; }

const X: float64[] = [0.0, 1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0];
const FLAT: float64[] = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0];
const SLOPED: float64[] = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0, 9.0];
const W: float64[] = [1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0, 1.0];

function fit(y: float64[], degree: int32): PolynomialFit {
	const f = solveLeastSquares(X, y, W, degree);
	if (f === null) { throw new Error("the fit failed"); }
	return f as PolynomialFit;
}

test "Least-squares fit: linear polynomial to line" {
	const f = fit(FLAT, 1 as int32);
	assert f.coefficients.length === 2 && approx(f.coefficients[0], 1.0) && approx(f.coefficients[1], 0.0) && approx(f.confidence, 1.0);
}

test "Least-squares fit: linear polynomial to sloped line" {
	const f = fit(SLOPED, 1 as int32);
	assert f.coefficients.length === 2 && approx(f.coefficients[0], 1.0) && approx(f.coefficients[1], 1.0) && approx(f.confidence, 1.0);
}

test "Least-squares fit: quadratic polynomial to line" {
	const f = fit(FLAT, 2 as int32);
	assert f.coefficients.length === 3 && approx(f.coefficients[0], 1.0) && approx(f.coefficients[1], 0.0) && approx(f.coefficients[2], 0.0) && approx(f.confidence, 1.0);
}

test "Least-squares fit: quadratic polynomial to sloped line" {
	const f = fit(SLOPED, 2 as int32);
	assert f.coefficients.length === 3 && approx(f.coefficients[0], 1.0) && approx(f.coefficients[1], 1.0) && approx(f.coefficients[2], 0.0) && approx(f.confidence, 1.0);
}

test "a fit of a higher degree than its samples is refused, as Flutter's solve returns null" {
	assert solveLeastSquares([0.0, 1.0], [1.0, 2.0], [1.0, 1.0], 3 as int32) === null;
}
